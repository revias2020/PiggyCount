import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../ai/prompt_template_store.dart';
import '../../providers/ai_providers.dart';
import '../../styles/tokens.dart';
import '../../widgets/ai/ai_setup_helpers.dart';
import '../../widgets/page_status.dart';
import '../../widgets/pig_toast.dart';

/// 提示词管理：编辑主模板与 BILL_GUARD。
class AiPromptManagePage extends ConsumerStatefulWidget {
  const AiPromptManagePage({super.key});

  @override
  ConsumerState<AiPromptManagePage> createState() =>
      _AiPromptManagePageState();
}

class _AiPromptManagePageState extends ConsumerState<AiPromptManagePage> {
  final _templateCtrl = TextEditingController();
  final _billGuardCtrl = TextEditingController();
  bool _loaded = false;
  bool _saving = false;
  bool _dirty = false;

  @override
  void initState() {
    super.initState();
    _templateCtrl.addListener(_markDirty);
    _billGuardCtrl.addListener(_markDirty);
    _load();
  }

  void _markDirty() {
    if (!_loaded || _dirty) return;
    setState(() => _dirty = true);
  }

  Future<void> _load() async {
    final config = await ref.read(promptTemplateStoreProvider).load();
    if (!mounted) return;
    _templateCtrl.text = config.template;
    _billGuardCtrl.text = config.billGuard;
    setState(() {
      _loaded = true;
      _dirty = false;
    });
  }

  @override
  void dispose() {
    _templateCtrl.dispose();
    _billGuardCtrl.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final template = _templateCtrl.text.trim();
    final billGuard = _billGuardCtrl.text.trim();
    if (template.isEmpty) {
      PigToast.show(context, '主提示词不能为空');
      return;
    }
    setState(() => _saving = true);
    try {
      await ref.read(promptTemplateStoreProvider).save(
            PromptTemplateConfig(
              template: template,
              billGuard: billGuard.isEmpty
                  ? PromptTemplateConfig.defaults().billGuard
                  : billGuard,
            ),
          );
      if (!mounted) return;
      setState(() => _dirty = false);
      PigToast.show(context, '已保存');
    } catch (e) {
      if (mounted) PigToast.show(context, '保存失败：$e');
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _reset() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('恢复默认'),
        content: const Text('将清除自定义提示词，恢复为内置默认。'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('取消'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('恢复'),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    setState(() => _saving = true);
    try {
      await ref.read(promptTemplateStoreProvider).reset();
      final defaults = PromptTemplateConfig.defaults();
      _templateCtrl.text = defaults.template;
      _billGuardCtrl.text = defaults.billGuard;
      if (!mounted) return;
      setState(() => _dirty = false);
      PigToast.show(context, '已恢复默认');
    } catch (e) {
      if (mounted) PigToast.show(context, '恢复失败：$e');
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: PigTokens.scaffoldBackground,
      appBar: AppBar(
        title: const Text('提示词管理'),
        actions: [
          TextButton(
            onPressed: _saving ? null : _reset,
            child: const Text('恢复默认'),
          ),
          TextButton(
            onPressed: (_saving || !_dirty || !_loaded) ? null : _save,
            child: _saving
                ? const SizedBox(
                    width: 16,
                    height: 16,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Text('保存'),
          ),
        ],
      ),
      body: !_loaded
          ? const AppLoading(message: '加载提示词…')
          : ListView(
              padding: const EdgeInsets.all(PigTokens.spaceLg),
              children: [
                const Text(
                  '可使用变量：{{BILL_GUARD}} {{INPUT_SOURCE}} {{CURRENT_TIME}} '
                  '{{CURRENT_DATE}} {{USER_TEXT}} {{CATEGORIES}} {{TAGS}}',
                  style: TextStyle(fontSize: 12, color: PigTokens.textTertiary),
                ),
                const SizedBox(height: PigTokens.spaceMd),
                aiSectionCard(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text(
                        '主提示词',
                        style: TextStyle(fontWeight: FontWeight.w700),
                      ),
                      const SizedBox(height: PigTokens.spaceSm),
                      TextField(
                        controller: _templateCtrl,
                        maxLines: 18,
                        minLines: 12,
                        style: const TextStyle(fontSize: 13, height: 1.4),
                        decoration: const InputDecoration(
                          filled: true,
                          fillColor: PigTokens.surfaceInput,
                          border:
                              OutlineInputBorder(borderSide: BorderSide.none),
                          contentPadding: EdgeInsets.all(PigTokens.spaceMd),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: PigTokens.spaceMd),
                aiSectionCard(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text(
                        'BILL_GUARD（仅图片）',
                        style: TextStyle(fontWeight: FontWeight.w700),
                      ),
                      const SizedBox(height: PigTokens.spaceXs),
                      const Text(
                        '替换主提示词中的 {{BILL_GUARD}}；文本/语音路径不注入。',
                        style: TextStyle(
                          fontSize: 12,
                          color: PigTokens.textTertiary,
                        ),
                      ),
                      const SizedBox(height: PigTokens.spaceSm),
                      TextField(
                        controller: _billGuardCtrl,
                        maxLines: 10,
                        minLines: 6,
                        style: const TextStyle(fontSize: 13, height: 1.4),
                        decoration: const InputDecoration(
                          filled: true,
                          fillColor: PigTokens.surfaceInput,
                          border:
                              OutlineInputBorder(borderSide: BorderSide.none),
                          contentPadding: EdgeInsets.all(PigTokens.spaceMd),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
    );
  }
}
