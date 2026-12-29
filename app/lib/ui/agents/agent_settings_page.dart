import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../client/dto.dart';
import '../../state/agent_install.dart';
import '../../state/app_state.dart';
import '../../state/settings_state.dart';
import '../common/widgets.dart';
import '../theme/status_colors.dart';
import 'agent_actions.dart';
import 'agent_icons.dart';
import 'detail_rows.dart';
import 'effort_picker.dart';
import 'install_actions.dart';
import 'mode_picker.dart';
import 'model_picker.dart';

/// 单个 Agent 的设置页（对齐 dsh-Go AgentSettingsPage）：对话详情面板「Agent 设置」行推入
class AgentSettingsPage extends ConsumerWidget {
  const AgentSettingsPage({required this.agentId, super.key});

  static Route<void> route(String agentId) => MaterialPageRoute<void>(builder: (_) => AgentSettingsPage(agentId: agentId));

  final String agentId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final directory = ref.watch(agentDirectoryProvider);
    final agent = directory.value?.agents.where((item) => item.id == agentId).firstOrNull;
    if (agent == null) {
      return Scaffold(
        appBar: AppBar(title: const Text('Agent 设置')),
        body: directory.when(
          loading: () => const Center(child: CircularProgressIndicator()),
          error: (error, _) => EmptyView('目录加载失败：$error', icon: Icons.cloud_off),
          data: (_) => const EmptyView('Agent 不存在', icon: Icons.search_off),
        ),
      );
    }
    final item = ref.watch(appStateProvider).value?.catalog.where((entry) => entry.id == agentId).firstOrNull;
    return Scaffold(
      appBar: AppBar(title: Text(agent.label)),
      body: _SettingsBody(agent: agent, item: item, userIds: directory.value!.userIds, builtinIds: directory.value!.builtinIds),
    );
  }
}

class _SettingsBody extends ConsumerWidget {
  const _SettingsBody({required this.agent, required this.item, required this.userIds, required this.builtinIds});

  final AgentEntry agent;
  final CatalogItem? item;
  final List<String> userIds;
  final List<String> builtinIds;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final muted = theme.textTheme.labelSmall?.copyWith(color: scheme.onSurfaceVariant);
    final install = ref.watch(agentInstallsProvider)[agent.id];
    final installing = install?.running ?? false;
    final available = item?.available ?? false;
    final installable = item?.installable ?? false;
    final userManaged = userIds.contains(agent.id);
    final builtin = builtinIds.contains(agent.id);
    // 默认值选择菜单不继承条目现有默认，避免「默认」项误标生效值
    final catalog = CatalogItem(
      id: agent.id,
      kind: agent.kind,
      label: agent.label,
      available: available,
      installable: installable,
      permissionModes: item?.permissionModes ?? permissionModesByKind[agent.kind] ?? const [],
      efforts: item?.efforts ?? effortLevelsByKind[agent.kind] ?? const [],
      models: agent.models,
    );
    final status = installing ? '安装中…' : (available ? '可用' : '未检测到 CLI');
    final statusColor = installing ? scheme.primary : (available ? AppStatusColors.of(context).ok : scheme.error);
    final showDefaults = agent.kind != acpKind;

    Future<void> pickModel(Rect anchor) async {
      final selection = await showModelPicker(context, anchor: anchor, agent: catalog, current: agent.defaultModel);
      if (selection == null || selection == (agent.defaultModel ?? '') || !context.mounted) return;
      await saveAgentDefaults(context, ref, agent, model: selection);
    }

    Future<void> pickEffort(Rect anchor) async {
      final selection = await showEffortPicker(
        context,
        anchor: anchor,
        agent: catalog,
        current: agent.defaultEffort,
        subtitle: catalog.label,
        defaultNote: '不指定，沿用 CLI 默认',
      );
      if (selection == null || selection == (agent.defaultEffort ?? '') || !context.mounted) return;
      await saveAgentDefaults(context, ref, agent, effort: selection);
    }

    Future<void> pickMode(Rect anchor) async {
      final selection = await showModePicker(context, anchor: anchor, agent: catalog, current: agent.defaultPermissionMode);
      if (selection == null || selection == (agent.defaultPermissionMode ?? '') || !context.mounted) return;
      await saveAgentDefaults(context, ref, agent, mode: selection);
    }

    Future<void> remove() async {
      final removed = await removeAgentFlow(context, ref, agent, builtin: builtin);
      if (removed && context.mounted) Navigator.of(context).pop();
    }

    return Align(
      alignment: Alignment.topCenter,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 760),
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(4, 12, 4, 4),
              child: Row(
                children: [
                  AgentIcon(agentId: agent.id, kind: agent.kind, size: 40),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          agent.label,
                          style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w600),
                          overflow: TextOverflow.ellipsis,
                        ),
                        const SizedBox(height: 3),
                        Row(
                          children: [
                            Container(
                              width: 8,
                              height: 8,
                              decoration: BoxDecoration(shape: BoxShape.circle, color: statusColor),
                            ),
                            const SizedBox(width: 6),
                            Expanded(
                              child: Text(
                                '$status · ${agentKindLabels[agent.kind] ?? agent.kind} · ${agent.id}',
                                style: muted,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                  InstallProgressGlyph(agentId: agent.id, label: agent.label, progress: install),
                  if (!available && installable && !installing)
                    Padding(
                      padding: const EdgeInsets.only(left: 4),
                      child: FilledButton.tonal(
                        onPressed: () => installAgentWithNotice(context, ref, catalog),
                        child: const Text('安装'),
                      ),
                    ),
                ],
              ),
            ),
            if (!available && !installable && !installing)
              Padding(
                padding: const EdgeInsets.fromLTRB(4, 8, 4, 0),
                child: Text('未检测到启动命令；请先安装 CLI，或在下方「编辑配置」里指定可执行文件路径', style: muted),
              ),
            if (showDefaults) ...[
              const _Heading('新对话默认值'),
              Card(
                margin: EdgeInsets.zero,
                child: Column(
                  children: [
                    DetailActionRow(
                      icon: Icons.memory_outlined,
                      label: '模型',
                      value: agent.defaultModel?.isNotEmpty == true ? agent.defaultModel! : '默认',
                      onTap: pickModel,
                    ),
                    if (catalog.efforts.isNotEmpty)
                      DetailActionRow(
                        icon: Icons.psychology_outlined,
                        label: '思考深度',
                        value: agent.defaultEffort?.isNotEmpty == true ? effortLabel(agent.defaultEffort!) : '默认',
                        onTap: pickEffort,
                      ),
                    if (catalog.permissionModes.isNotEmpty)
                      DetailActionRow(
                        icon: Icons.shield_outlined,
                        label: '权限模式',
                        value: agent.defaultPermissionMode?.isNotEmpty == true ? agent.defaultPermissionMode! : '默认',
                        onTap: pickMode,
                      ),
                  ],
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(4, 8, 4, 0),
                child: Text('仅影响之后新建的对话；已有对话可在头部胶囊单独覆盖', style: muted),
              ),
            ],
            const _Heading('配置'),
            Card(
              margin: EdgeInsets.zero,
              child: Column(
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(14, 10, 14, 10),
                    child: Column(
                      children: [
                        DetailRow('类型', '${agentKindLabels[agent.kind] ?? agent.kind} · ${agent.id}'),
                        DetailRow('启动命令', [agent.command, ...agent.args].join(' '), selectable: true),
                      ],
                    ),
                  ),
                  const Divider(height: 1),
                  DetailActionRow(
                    icon: Icons.edit_outlined,
                    label: '编辑配置',
                    value: '',
                    onTap: (_) => editAgentFlow(context, ref, agent),
                  ),
                  if (userManaged)
                    DetailActionRow(
                      icon: builtin ? Icons.restore : Icons.delete_outline,
                      label: builtin ? '恢复默认' : '删除 Agent',
                      value: '',
                      onTap: (_) => remove(),
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _Heading extends StatelessWidget {
  const _Heading(this.label);

  final String label;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(4, 20, 4, 8),
    child: Text(label, style: Theme.of(context).textTheme.titleMedium),
  );
}
