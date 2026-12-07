import 'dart:typed_data';

import '../services/ai/exchange_rate_service.dart';
import '../services/system/logger_service.dart';
import 'ai_provider_config.dart';
import 'ai_provider_store.dart';
import 'ai_vision_failure.dart';
import 'bill_info.dart';
import 'extraction_context.dart';
import 'json_response_parser.dart';
import 'openai_compatible_client.dart';
import 'prompt_builder.dart';
import 'prompt_template_store.dart';

/// 从文本/图片提取 [BillInfo]；不落库。按能力绑定解析服务商（ADR-009）。
class AiExtractionEngine {
  AiExtractionEngine({
    AiProviderStore? providerStore,
    OpenAiCompatibleClient? client,
    PromptBuilder? promptBuilder,
    PromptTemplateStore? promptStore,
    JsonResponseParser? parser,
    ExchangeRateService? exchangeRates,
  })  : _store = providerStore ?? AiProviderStore(),
        _client = client ?? OpenAiCompatibleClient(),
        _prompts = promptBuilder ?? const PromptBuilder(),
        _promptStore = promptStore ?? PromptTemplateStore(),
        _parser = parser ?? const JsonResponseParser(),
        _fx = exchangeRates ?? ExchangeRateService();

  final AiProviderStore _store;
  final OpenAiCompatibleClient _client;
  final PromptBuilder _prompts;
  final PromptTemplateStore _promptStore;
  final JsonResponseParser _parser;
  final ExchangeRateService _fx;

  Future<List<BillInfo>> extractFromText({
    required String text,
    required AiExtractionContext context,
  }) async {
    final provider = await _store.resolve(AiCapabilityKind.text);
    final custom = await _promptStore.load();
    final prompt = _prompts.build(
      context: context,
      inputSource: '从以下用户描述中',
      userText: text,
      template: custom.template,
    );
    final raw = await _client.chat(provider: provider, userPrompt: prompt);
    return _fx.convertAllToCny(_parser.parse(raw));
  }

  /// 前台图片识别：每服务商仅 1 次；失败立即切换下一已测通候选（ADR-055）。
  Future<List<BillInfo>> extractFromImage({
    required Uint8List imageBytes,
    required AiExtractionContext context,
    String mimeType = 'image/jpeg',
    AiVisionSwitchCallback? onSwitch,
  }) async {
    final providers = await _store.listVisionFallbackProviders();
    return _extractFromImageWithProviders(
      providers: providers,
      imageBytes: imageBytes,
      context: context,
      mimeType: mimeType,
      onSwitch: onSwitch,
    );
  }

  /// 语音直接记账：音频 → BillInfo（ADR-052）。
  Future<List<BillInfo>> extractFromVoice({
    required Uint8List audioBytes,
    required AiExtractionContext context,
    String format = 'wav',
  }) async {
    final provider = await _store.resolve(AiCapabilityKind.voice);
    final custom = await _promptStore.load();
    final prompt = _prompts.build(
      context: context,
      inputSource: '分析用户口述的记账内容，从中',
      template: custom.template,
    );
    final raw = await _client.voice(
      provider: provider,
      audioBytes: audioBytes,
      prompt: prompt,
      format: format,
    );
    return _fx.convertAllToCny(_parser.parse(raw));
  }

  /// 后台直存：每已测通服务商仅 1 次；失败立即换下一候选（ADR-072；对齐 ADR-055）。
  ///
  /// [recreateHttpClientOnFirstTransport]：任一商首次传输失败即重建 Client，
  /// 再从头跑完整轮换商一次（ADR-073；不先打完所有商再重建）。
  Future<List<BillInfo>> extractFromImageWithFallback({
    required Uint8List imageBytes,
    required AiExtractionContext context,
    String mimeType = 'image/jpeg',
    bool recreateHttpClientOnFirstTransport = false,
  }) async {
    final providers = await _store.listVisionFallbackProviders();
    return _extractFromImageWithProviders(
      providers: providers,
      imageBytes: imageBytes,
      context: context,
      mimeType: mimeType,
      recreateHttpClientOnFirstTransport: recreateHttpClientOnFirstTransport,
    );
  }

  Future<List<BillInfo>> _extractFromImageWithProviders({
    required List<AiServiceProvider> providers,
    required Uint8List imageBytes,
    required AiExtractionContext context,
    required String mimeType,
    AiVisionSwitchCallback? onSwitch,
    bool recreateHttpClientOnFirstTransport = false,
  }) async {
    if (providers.isEmpty) {
      throw AiCapabilityNotReadyException(
        '未绑定「图片理解」服务商，请到「我的 → AI 设置」配置',
      );
    }

    final custom = await _promptStore.load();
    final prompt = _prompts.build(
      context: context,
      inputSource: '分析支付账单截图，从中',
      billGuard: custom.billGuard,
      template: custom.template,
    );

    Object? lastError;
    var mayRecreateOnTransport = recreateHttpClientOnFirstTransport;
    for (var providerIndex = 0;
        providerIndex < providers.length;
        providerIndex++) {
      final provider = providers[providerIndex];
      try {
        final raw = await _client.vision(
          provider: provider,
          imageBytes: imageBytes,
          prompt: prompt,
          mimeType: mimeType,
        );
        return _fx.convertAllToCny(_parser.parse(raw));
      } catch (e) {
        lastError = e;
        if (mayRecreateOnTransport && isAiTransportFailure(e)) {
          mayRecreateOnTransport = false;
          logger.info(
            'AI',
            '首次传输失败 provider=${provider.name}，'
            '重建 HTTP Client 后整轮换商',
          );
          _client.recreateHttpClient();
          providerIndex = -1; // 下一轮从 0 重跑完整列表
          continue;
        }
        final next = providerIndex + 1 < providers.length
            ? providers[providerIndex + 1]
            : null;
        if (next != null) {
          logger.info(
            'AI',
            '切换 provider=${next.name} model=${next.visionModel} 重试',
          );
          onSwitch?.call(
            AiVisionSwitchEvent(
              failureMessage: aiVisionErrorMessage(e),
              nextProviderName: next.name,
              nextModel: next.visionModel,
            ),
          );
        }
      }
    }

    final err = lastError;
    final kind = err != null && isAiTransportFailure(err)
        ? AiVisionFailureKind.transport
        : AiVisionFailureKind.api;
    throw AiVisionExhaustedException(
      kind: kind,
      message: err == null ? '识别失败' : aiVisionErrorMessage(err),
      providersAttempted: providers.length,
    );
  }
}
