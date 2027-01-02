import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../client/dto.dart';
import '../../state/agent_models.dart';
import '../../state/dsh_state.dart';
import '../../state/settings_state.dart';
import '../agents/settings/agent_actions.dart';
import '../agents/agent_icons.dart';
import '../agents/effort_picker.dart';
import '../agents/model_labels.dart';
import '../common/fleet_dialog.dart';
import '../common/guard.dart';
import '../common/segmented_pill.dart';
import '../common/settings_kit.dart';
import '../common/widgets.dart';
import '../dsh/dsh_labels.dart';
import '../dsh/dsh_settings_page.dart';

const _customModelTag = '__custom__';

/// 设置页「模型与 API」分区：API 调用相关配置——DSH 默认路由 + 各外部 Agent 默认模型/思考深度
class ModelConfigSection extends ConsumerWidget {
  const ModelConfigSection({super.key});

  Future<void> _pickDefaultModel(BuildContext context, WidgetRef ref, AgentEntry agent) async {
    final next = await showDialog<({String model, String effort})>(
      context: context,
      builder: (_) => _DefaultModelDialog(agent: agent),
    );
    if (next == null || !context.mounted) return;
    if (next.model == (agent.defaultModel ?? '') && next.effort == (agent.defaultEffort ?? '')) return;
    await guardApi(
      context,
      () => ref
          .read(agentDirectoryProvider.notifier)
          .saveAgent(agentDefaultModelPayload(agent, next.model, defaultEffort: next.effort)),
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final directory = ref.watch(agentDirectoryProvider);
    final catalog = ref.watch(dshModelsProvider);
    return SettingsPageBody(
      title: '模型与 API',
      subtitle: 'API 调用相关设置：外部 Agent 的默认模型与思考深度，以及 DSH 默认路由；单个对话里仍可在头部胶囊中覆盖',
      children: [
        const SettingsGroupTitle('外部 Agent 默认模型'),
        directory.when(
          loading: () => const Padding(
            padding: EdgeInsets.all(24),
            child: Center(child: CircularProgressIndicator()),
          ),
          error: (error, _) => EmptyView('目录加载失败：$error', icon: Icons.cloud_off),
          data: (data) {
            final agents = [
              for (final agent in data.agents)
                if (agent.kind != acpKind) agent,
            ];
            return SettingsGroupCard(
              children: [
                for (final agent in agents)
                  _AgentModelTile(agent: agent, onTap: () => _pickDefaultModel(context, ref, agent)),
              ],
            );
          },
        ),
        const SizedBox(height: settingsSectionGap),
        const SettingsGroupTitle(dshAgentLabel),
        catalog.when(
          loading: () => const Padding(
            padding: EdgeInsets.all(24),
            child: Center(child: CircularProgressIndicator()),
          ),
          error: (error, _) => EmptyView('引擎模型目录不可用：$error', icon: Icons.cloud_off),
          data: (catalog) => SettingsGroupCard(
            children: [_DshModelTile(catalog, onTap: () => Navigator.of(context).push(DshSettingsPage.route()))],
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
    final scheme = Theme.of(context).colorScheme;
    final model = agent.defaultModel;
    final effort = agent.defaultEffort;
    final hasModel = model != null && model.isNotEmpty;
    final hasEffort = effort != null && effort.isNotEmpty;
    final parts = [hasModel ? '默认模型：$model' : '默认模型：未设置（用 CLI 自身默认）', if (hasEffort) '思考深度：${effortLabel(effort)}'];
    return SettingsRow(
      leading: AgentIcon(agentId: agent.id, kind: agent.kind, size: 20),
      title: agent.label,
      subtitle: parts.join(' · '),
      subtitleColor: hasModel || hasEffort ? scheme.primary : scheme.onSurfaceVariant,
      onTap: onTap,
    );
  }
}

class _DshModelTile extends StatelessWidget {
  const _DshModelTile(this.catalog, {required this.onTap});

  final ModelsCatalog catalog;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return SettingsRow(
      leading: const AgentIcon.dsh(size: 20),
      title: dshAgentLabel,
      subtitle: dshDefaultModelSummary(catalog),
      onTap: onTap,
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
  late String _effort = widget.agent.defaultEffort ?? '';

  String _initialModel() {
    final current = widget.agent.defaultModel ?? '';
    if (current.isEmpty || isDefaultModelAlias(current)) return '';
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
    Navigator.of(context).pop((model: value, effort: _effort));
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final grey = theme.textTheme.labelSmall?.copyWith(color: scheme.onSurfaceVariant);
    final probed = ref.watch(agentModelsProvider(widget.agent.id));
    final staticModels = widget.agent.models ?? const <String>[];
    final dynamicModels = probed.value ?? const <AgentModel>[];
    final merged = <String>[
      ...staticModels.where((model) => !isDefaultModelAlias(model)),
      for (final model in dynamicModels)
        if (!isDefaultModelAlias(model.id) && !staticModels.contains(model.id)) model.id,
    ];
    // 探测目录加载后手填模型若恰好在目录里，回显为目录项而非「自定义」
    final customText = _customController.text.trim();
    final matchedModel = _model == _customModelTag && merged.contains(customText) ? customText : null;
    final displayModel = matchedModel ?? _model;
    final showCustomField = _model == _customModelTag && matchedModel == null;
    final saveDisabled = showCustomField && customText.isEmpty;
    final efforts = effortLevelsByKind[widget.agent.kind] ?? const <String>[];
    return FleetDialog(
      title: '默认模型 · ${widget.agent.label}',
      maxWidth: 440,
      actions: [
        const DialogCancelButton(),
        DialogPrimaryButton(label: '保存', onPressed: saveDisabled ? null : _save),
      ],
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          FieldBlock(
            label: '默认模型',
            child: DropdownButtonFormField<String>(
              key: ValueKey(displayModel),
              initialValue: displayModel,
              isExpanded: true,
              decoration: const InputDecoration(),
              items: [
                const DropdownMenuItem(value: '', child: Text('无（用 CLI 自身默认）')),
                for (final model in merged) DropdownMenuItem(value: model, child: Text(model)),
                const DropdownMenuItem(value: _customModelTag, child: Text('自定义…')),
              ],
              onChanged: (value) => setState(() => _model = value ?? ''),
            ),
          ),
          if (showCustomField) ...[
            const SizedBox(height: 14),
            FieldBlock(
              label: '模型名',
              child: TextField(
                controller: _customController,
                onChanged: (_) => setState(() {}),
                decoration: const InputDecoration(),
              ),
            ),
          ],
          if (efforts.isNotEmpty) ...[
            const SizedBox(height: 18),
            Padding(
              padding: const EdgeInsets.only(left: 4, bottom: 8),
              child: Text(
                '默认思考深度',
                style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: scheme.onSurface),
              ),
            ),
            SegmentedPill<String>(
              key: ValueKey('default-effort-${widget.agent.id}'),
              segments: [
                const PillSegment('', '默认'),
                for (final effort in efforts) PillSegment(effort, effortLabel(effort)),
              ],
              selected: _effort,
              onChanged: (value) => setState(() => _effort = value),
            ),
          ],
          if (probed.isLoading)
            Padding(
              padding: const EdgeInsets.only(top: 10),
              child: Text('正在探测模型目录…', style: grey),
            ),
        ],
      ),
    );
  }
}
