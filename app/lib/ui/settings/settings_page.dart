import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../client/dto.dart';
import '../../state/app_state.dart';
import '../../state/dsh_state.dart';
import '../../state/settings_state.dart';
import '../common/guard.dart';
import '../common/widgets.dart';
import '../agents/mode_sheet.dart' show dangerousModes;
import '../shell/sidebar_frame.dart';
import '../theme/status_colors.dart';
import 'agent_edit_dialog.dart';

class SettingsPage extends ConsumerWidget {
  const SettingsPage({super.key});

  Future<void> _add(BuildContext context, WidgetRef ref) async {
    final payload = await showAgentEditDialog(context);
    if (payload == null || !context.mounted) return;
    await guardApi(context, () => ref.read(agentDirectoryProvider.notifier).saveAgent(payload));
  }

  Future<void> _edit(BuildContext context, WidgetRef ref, AgentEntry agent) async {
    final payload = await showAgentEditDialog(context, existing: agent);
    if (payload == null || !context.mounted) return;
    await guardApi(context, () => ref.read(agentDirectoryProvider.notifier).saveAgent(payload));
  }

  // 内置条目的「删除」= 恢复默认；纯自定义条目直接删除。运行中的对话不受影响，空闲进程即时回收
  Future<void> _remove(BuildContext context, WidgetRef ref, AgentEntry agent, {required bool builtin}) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(builtin ? '恢复默认？' : '删除 Agent？'),
        content: Text(builtin ? '「${agent.label}」将恢复为内置配置。' : '「${agent.label}」将被删除，已有对话保留但不能再发消息给它。'),
        actions: [
          TextButton(onPressed: () => Navigator.of(context).pop(false), child: const Text('取消')),
          FilledButton(
            style: builtin ? null : FilledButton.styleFrom(backgroundColor: Theme.of(context).colorScheme.error),
            onPressed: () => Navigator.of(context).pop(true),
            child: Text(builtin ? '恢复默认' : '删除'),
          ),
        ],
      ),
    );
    if (confirmed != true || !context.mounted) return;
    await guardApi(context, () => ref.read(agentDirectoryProvider.notifier).removeAgent(agent.id));
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final directory = ref.watch(agentDirectoryProvider);
    final appState = ref.watch(appStateProvider).value;
    final engine = ref.watch(dshSessionsProvider).value?.engine;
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
                  _SectionHeader(label: 'Agent 目录', onAdd: () => _add(context, ref)),
                  directory.when(
                    loading: () => const Padding(
                      padding: EdgeInsets.all(24),
                      child: Center(child: CircularProgressIndicator()),
                    ),
                    error: (error, _) => EmptyView('目录加载失败：$error', icon: Icons.cloud_off),
                    data: (data) => Column(
                      children: [
                        for (final agent in data.agents)
                          _AgentTile(
                            agent: agent,
                            item: appState?.catalog.where((item) => item.id == agent.id).firstOrNull,
                            userManaged: data.userIds.contains(agent.id),
                            builtin: data.builtinIds.contains(agent.id),
                            onEdit: () => _edit(context, ref, agent),
                            onRemove: () => _remove(context, ref, agent, builtin: data.builtinIds.contains(agent.id)),
                          ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 24),
                  const _SectionHeader(label: '关于'),
                  Card(
                    margin: EdgeInsets.zero,
                    child: Column(
                      children: [
                        ListTile(leading: const Icon(Icons.memory_outlined), title: const Text('DSH 引擎'), subtitle: Text(engine ?? '未连接')),
                        const Divider(height: 1),
                        ListTile(
                          leading: const Icon(Icons.folder_outlined),
                          title: const Text('Agent 数据目录'),
                          subtitle: SelectableText(appState?.dataDir ?? '—'),
                        ),
                        const Divider(height: 1),
                        ListTile(
                          leading: const Icon(Icons.home_outlined),
                          title: const Text('默认工作区目录'),
                          subtitle: SelectableText(appState?.home ?? '—'),
                        ),
                      ],
                    ),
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

class _SectionHeader extends StatelessWidget {
  const _SectionHeader({required this.label, this.onAdd});

  final String label;
  final VoidCallback? onAdd;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(4, 8, 4, 8),
      child: Row(
        children: [
          Expanded(child: Text(label, style: Theme.of(context).textTheme.titleMedium)),
          if (onAdd != null) IconButton(tooltip: '添加 Agent', onPressed: onAdd, icon: const Icon(Icons.add)),
        ],
      ),
    );
  }
}

class _AgentTile extends StatelessWidget {
  const _AgentTile({
    required this.agent,
    required this.item,
    required this.userManaged,
    required this.builtin,
    required this.onEdit,
    required this.onRemove,
  });

  final AgentEntry agent;
  final CatalogItem? item;
  final bool userManaged;
  final bool builtin;
  final VoidCallback onEdit;
  final VoidCallback onRemove;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final available = item?.available ?? false;
    final grey = theme.textTheme.labelSmall?.copyWith(color: scheme.onSurfaceVariant);
    final command = [agent.command, ...agent.args].join(' ');
    return Card(
      margin: const EdgeInsets.only(bottom: 8),
      child: ListTile(
        leading: Tooltip(
          message: available ? '可用' : '未检测到 CLI',
          child: Icon(Icons.circle, size: 12, color: available ? AppStatusColors.of(context).ok : scheme.error),
        ),
        title: Text(agent.label),
        subtitle: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('${agent.id} · ${agentKindLabels[agent.kind] ?? agent.kind} · $command', style: grey),
            if (agent.defaultModel != null || agent.defaultPermissionMode != null)
              Text(
                [
                  if (agent.defaultModel != null) '默认模型 ${agent.defaultModel}',
                  if (agent.defaultPermissionMode != null) '默认权限 ${agent.defaultPermissionMode}',
                ].join(' · '),
                style: TextStyle(
                  fontSize: 12,
                  color: dangerousModes.contains(agent.defaultPermissionMode) ? scheme.error : scheme.primary,
                ),
              ),
          ],
        ),
        trailing: PopupMenuButton<String>(
          tooltip: 'Agent 操作',
          onSelected: (action) => action == 'edit' ? onEdit() : onRemove(),
          itemBuilder: (context) => [
            const PopupMenuItem(value: 'edit', child: Text('编辑')),
            if (userManaged) PopupMenuItem(value: 'remove', child: Text(builtin ? '恢复默认' : '删除')),
          ],
        ),
      ),
    );
  }
}
