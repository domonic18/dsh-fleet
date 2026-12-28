import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../client/dto.dart';
import '../../state/agent_install.dart';
import '../../state/app_state.dart';
import '../../state/settings_state.dart';
import '../agents/agent_icons.dart';
import '../agents/install_actions.dart';
import '../agents/mode_picker.dart' show dangerousModes;
import '../common/guard.dart';
import '../common/widgets.dart';
import '../theme/status_colors.dart';
import 'agent_edit_dialog.dart';

/// 设置页「Agent 配置」分区：目录列表 + 增删改
class AgentConfigSection extends ConsumerWidget {
  const AgentConfigSection({super.key});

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
    final theme = Theme.of(context);
    final directory = ref.watch(agentDirectoryProvider);
    final appState = ref.watch(appStateProvider).value;
    final installs = ref.watch(agentInstallsProvider);
    return Align(
      alignment: Alignment.topCenter,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 760),
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(4, 8, 4, 4),
              child: Text('Agent 配置', style: theme.textTheme.titleLarge),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(4, 0, 4, 8),
              child: Text(
                '管理可用 Agent 的启动命令、默认模型与权限；单个对话可在头部模型胶囊覆盖',
                style: theme.textTheme.labelSmall?.copyWith(color: theme.colorScheme.onSurfaceVariant),
              ),
            ),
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
                      install: installs[agent.id],
                      userManaged: data.userIds.contains(agent.id),
                      builtin: data.builtinIds.contains(agent.id),
                      onEdit: () => _edit(context, ref, agent),
                      onRemove: () => _remove(context, ref, agent, builtin: data.builtinIds.contains(agent.id)),
                      onInstall: () => _install(context, ref, agent),
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  // 未安装但有一键安装通道（钉版本 npm 包）的 Agent：行尾「安装」直接跑，无确认
  Future<void> _install(BuildContext context, WidgetRef ref, AgentEntry agent) async {
    final item = ref.read(appStateProvider).value?.catalog.where((candidate) => candidate.id == agent.id).firstOrNull;
    if (item != null) await installAgentWithNotice(context, ref, item);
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
    required this.install,
    required this.userManaged,
    required this.builtin,
    required this.onEdit,
    required this.onRemove,
    required this.onInstall,
  });

  final AgentEntry agent;
  final CatalogItem? item;
  final AgentInstallProgress? install;
  final bool userManaged;
  final bool builtin;
  final VoidCallback onEdit;
  final VoidCallback onRemove;
  final VoidCallback onInstall;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final available = item?.available ?? false;
    final installable = item?.installable ?? false;
    final grey = theme.textTheme.labelSmall?.copyWith(color: scheme.onSurfaceVariant);
    final command = [agent.command, ...agent.args].join(' ');
    return Card(
      margin: const EdgeInsets.only(bottom: 8),
      child: ListTile(
        leading: AgentIcon(agentId: agent.id, kind: agent.kind, size: 20),
        title: Row(
          children: [
            Expanded(child: Text(agent.label, overflow: TextOverflow.ellipsis)),
            Tooltip(
              message: available ? '可用' : '未检测到 CLI',
              child: Icon(Icons.circle, size: 10, color: available ? AppStatusColors.of(context).ok : scheme.error),
            ),
          ],
        ),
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
        trailing: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            InstallProgressGlyph(agentId: agent.id, label: agent.label, progress: install),
            if (!available && installable && install?.running != true)
              TextButton(onPressed: onInstall, child: const Text('安装')),
            PopupMenuButton<String>(
              tooltip: 'Agent 操作',
              onSelected: (action) => action == 'edit' ? onEdit() : onRemove(),
              itemBuilder: (context) => [
                const PopupMenuItem(value: 'edit', child: Text('编辑')),
                if (userManaged) PopupMenuItem(value: 'remove', child: Text(builtin ? '恢复默认' : '删除')),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
