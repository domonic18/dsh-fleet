import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../client/dto.dart';
import '../../state/agent_models.dart';
import '../../state/dsh_state.dart';
import '../../state/settings_state.dart';
import '../agents/agent_icons.dart';
import '../common/guard.dart';
import '../common/widgets.dart';
import '../shell/sidebar_frame.dart';

const _customModelTag = '__custom__';

// directory/save 要求带全量条目字段，只改 defaultModel；空串 = 清除默认模型
Map<String, dynamic> agentDefaultModelPayload(AgentEntry agent, String defaultModel) {
  final payload = <String, dynamic>{
    'id': agent.id,
    'label': agent.label,
    'command': agent.command,
    'args': agent.args,
  };
  final models = agent.models;
  if (models != null && models.isNotEmpty) payload['models'] = models;
  final permissionMode = agent.defaultPermissionMode;
  if (permissionMode != null && permissionMode.isNotEmpty) payload['defaultPermissionMode'] = permissionMode;
  final trimmed = defaultModel.trim();
  if (trimmed.isNotEmpty) payload['defaultModel'] = trimmed;
  return payload;
}

class ModelConfigPage extends ConsumerWidget {
  const ModelConfigPage({super.key});

  Future<void> _pickDefaultModel(BuildContext context, WidgetRef ref, AgentEntry agent) async {
    final next = await showDialog<String>(context: context, builder: (_) => _DefaultModelDialog(agent: agent));
    if (next == null || !context.mounted) return;
    if (next == (agent.defaultModel ?? '')) return;
    await guardApi(context, () => ref.read(agentDirectoryProvider.notifier).saveAgent(agentDefaultModelPayload(agent, next)));
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final directory = ref.watch(agentDirectoryProvider);
    final catalog = ref.watch(dshModelsProvider);
    return Row(
      children: [
        const WorkbenchSidebar(child: SizedBox.shrink()),
        const VerticalDivider(width: 1),
        Expanded(
          child: Align(
            alignment: Alignment.topCenter,
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 760),
              child: ListView(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(4, 8, 4, 4),
                    child: Text('模型配置', style: theme.textTheme.titleLarge),
                  ),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(4, 0, 4, 8),
                    child: Text(
                      '各 Agent 的默认模型；单个对话里仍可在头部模型胶囊中覆盖',
                      style: theme.textTheme.labelSmall?.copyWith(color: theme.colorScheme.onSurfaceVariant),
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(4, 8, 4, 8),
                    child: Text('Agent 默认模型', style: theme.textTheme.titleMedium),
                  ),
                  directory.when(
                    loading: () => const Padding(
                      padding: EdgeInsets.all(24),
                      child: Center(child: CircularProgressIndicator()),
                    ),
                    error: (error, _) => EmptyView('目录加载失败：$error', icon: Icons.cloud_off),
                    data: (data) => Column(
                      children: [
                        for (final agent in data.agents)
                          if (agent.kind != acpKind)
                            _AgentModelTile(agent: agent, onTap: () => _pickDefaultModel(context, ref, agent)),
                      ],
                    ),
                  ),
                  const SizedBox(height: 24),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(4, 8, 4, 8),
                    child: Text('DeepSeek 原生', style: theme.textTheme.titleMedium),
                  ),
                  catalog.when(
                    loading: () => const Padding(
                      padding: EdgeInsets.all(24),
                      child: Center(child: CircularProgressIndicator()),
                    ),
                    error: (error, _) => EmptyView('引擎模型目录不可用：$error', icon: Icons.cloud_off),
                    data: (catalog) => _DshModelCard(catalog),
                  ),
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _AgentModelTile extends StatelessWidget {
  const _AgentModelTile({required this.agent, required this.onTap});

  final AgentEntry agent;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final model = agent.defaultModel;
    return Card(
      margin: const EdgeInsets.only(bottom: 8),
      child: ListTile(
        leading: Icon(agentIcon(agent.id, agent.kind), size: 20, color: scheme.onSurfaceVariant),
        title: Text(agent.label),
        subtitle: Text(
          model == null || model.isEmpty ? '默认模型：未设置（用 CLI 自身默认）' : '默认模型：$model',
          style: theme.textTheme.labelSmall?.copyWith(color: model == null || model.isEmpty ? scheme.onSurfaceVariant : scheme.primary),
        ),
        trailing: Icon(Icons.chevron_right_rounded, size: 18, color: scheme.onSurfaceVariant),
        onTap: onTap,
      ),
    );
  }
}

class _DshModelCard extends StatelessWidget {
  const _DshModelCard(this.catalog);

  final ModelsCatalog catalog;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final defaultRef = catalog.defaultRef;
    final total = catalog.groups.fold<int>(0, (sum, group) => sum + group.models.length);
    return Card(
      margin: EdgeInsets.zero,
      child: ListTile(
        leading: Icon(dshAgentIcon, size: 20, color: scheme.onSurfaceVariant),
        title: const Text('DeepSeek 原生'),
        subtitle: Text(
          defaultRef == null ? '未配置默认路由，使用引擎默认模型' : '默认模型 ${defaultRef.provider}/${defaultRef.model} · $total 个可选模型',
          style: theme.textTheme.labelSmall?.copyWith(color: scheme.onSurfaceVariant),
        ),
      ),
    );
  }
}

class _DefaultModelDialog extends ConsumerStatefulWidget {
  const _DefaultModelDialog({required this.agent});

  final AgentEntry agent;

  @override
  ConsumerState<_DefaultModelDialog> createState() => _DefaultModelDialogState();
}

class _DefaultModelDialogState extends ConsumerState<_DefaultModelDialog> {
  final _customController = TextEditingController();
  late String _model = _initialModel();

  String _initialModel() {
    final current = widget.agent.defaultModel ?? '';
    if (current.isEmpty) return '';
    if ((widget.agent.models ?? const <String>[]).contains(current)) return current;
    _customController.text = current;
    return _customModelTag;
  }

  @override
  void dispose() {
    _customController.dispose();
    super.dispose();
  }

  void _save() {
    final value = _model == _customModelTag ? _customController.text.trim() : _model;
    Navigator.of(context).pop(value);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final grey = theme.textTheme.labelSmall?.copyWith(color: theme.colorScheme.onSurfaceVariant);
    final probed = ref.watch(agentModelsProvider(widget.agent.id));
    final staticModels = widget.agent.models ?? const <String>[];
    final dynamicModels = probed.value ?? const <AgentModel>[];
    final merged = <String>[
      ...staticModels,
      for (final model in dynamicModels)
        if (!staticModels.contains(model.id)) model.id,
    ];
    // 探测目录加载后手填模型若恰好在目录里，回显为目录项而非「自定义」
    final customText = _customController.text.trim();
    final matchedModel = _model == _customModelTag && merged.contains(customText) ? customText : null;
    final displayModel = matchedModel ?? _model;
    final showCustomField = _model == _customModelTag && matchedModel == null;
    final saveDisabled = showCustomField && customText.isEmpty;
    return AlertDialog(
      title: Text('默认模型 · ${widget.agent.label}'),
      content: SizedBox(
        width: 380,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            DropdownButtonFormField<String>(
              key: ValueKey(displayModel),
              initialValue: displayModel,
              isExpanded: true,
              decoration: const InputDecoration(labelText: '默认模型', isDense: true),
              items: [
                const DropdownMenuItem(value: '', child: Text('无（用 CLI 自身默认）')),
                for (final model in merged) DropdownMenuItem(value: model, child: Text(model)),
                const DropdownMenuItem(value: _customModelTag, child: Text('自定义…')),
              ],
              onChanged: (value) => setState(() => _model = value ?? ''),
            ),
            if (showCustomField) ...[
              const SizedBox(height: 8),
              TextField(
                controller: _customController,
                onChanged: (_) => setState(() {}),
                decoration: const InputDecoration(labelText: '模型名', isDense: true),
              ),
            ],
            if (probed.isLoading)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text('正在探测模型目录…', style: grey),
              ),
          ],
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('取消')),
        FilledButton(onPressed: saveDisabled ? null : _save, child: const Text('保存')),
      ],
    );
  }
}
