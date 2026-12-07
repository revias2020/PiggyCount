import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import 'prompt_builder.dart';

/// 用户可编辑的提示词配置。
class PromptTemplateConfig {
  const PromptTemplateConfig({
    required this.template,
    required this.billGuard,
  });

  final String template;
  final String billGuard;

  factory PromptTemplateConfig.defaults() => const PromptTemplateConfig(
        template: PromptBuilder.defaultTemplate,
        billGuard: PromptBuilder.billGuardForImage,
      );

  Map<String, dynamic> toJson() => {
        'template': template,
        'billGuard': billGuard,
      };

  factory PromptTemplateConfig.fromJson(Map<String, dynamic> json) {
    final defaults = PromptTemplateConfig.defaults();
    final template = (json['template'] as String?)?.trim();
    final billGuard = (json['billGuard'] as String?)?.trim();
    return PromptTemplateConfig(
      template: (template == null || template.isEmpty)
          ? defaults.template
          : template,
      billGuard: (billGuard == null || billGuard.isEmpty)
          ? defaults.billGuard
          : billGuard,
    );
  }
}

/// 持久化自定义提示词（SharedPreferences）。
class PromptTemplateStore {
  static const prefsKey = 'ai_prompt_template_v1';

  Future<PromptTemplateConfig> load() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(prefsKey);
    if (raw == null || raw.isEmpty) return PromptTemplateConfig.defaults();
    try {
      return PromptTemplateConfig.fromJson(
        jsonDecode(raw) as Map<String, dynamic>,
      );
    } catch (_) {
      return PromptTemplateConfig.defaults();
    }
  }

  Future<void> save(PromptTemplateConfig config) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(prefsKey, jsonEncode(config.toJson()));
  }

  Future<void> reset() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(prefsKey);
  }
}
