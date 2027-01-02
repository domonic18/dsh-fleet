import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../client/dto.dart';
import '../../state/agent_install.dart';
import '../../state/app_state.dart';
import '../../state/settings_state.dart';
import '../agents/settings/agent_actions.dart';
import '../agents/settings/agent_edit_dialog.dart';
import '../agents/agent_icons.dart';
import '../agents/settings/agent_labels.dart';
import '../agents/settings/agent_settings_page.dart';
import '../agents/settings/install_actions.dart';
import '../common/guard.dart';
import '../common/settings_kit.dart';
import '../common/widgets.dart';
import '../theme/status_colors.dart';

/// 设置页「Agent」分区：Agent 实体管理（目录列表 + 安装/增删改），默认模型与 API 调用配置在「模型与 API」
class AgentConfigSection extends ConsumerWidget {
  const AgentConfigSection({super.key});

  Future<void> _add(BuildContext context, WidgetRef ref) async {
    final payload = await showAgentEditDialog(context);
    if (payload == null || !context.mounted) return;
    await guardApi(context, () => ref.read(agentDirectoryProvider.notifier).saveAgent(payload));
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final scheme = Theme.of(context).colorScheme;
    final directory = ref.watch(agentDirectoryProvider);
    final appState = ref.watch(appStateProvider).value;
    final installs = ref.watch(agentInstallsProvider);
    return SettingsPageBody(
      title: 'Agent 配置',
      subtitle: '管理可用 Agent 的启动命令与安装状态；默认模型与思考深度在「模型与 API」里设置',
      children: [
        SettingsGroupTitle(
          'Agent 目录',
          trailing: IconButton(
            tooltip: '添加 Agent',
            onPressed: () => _add(context, ref),
            icon: const Icon(Icons.add_rounded, size: 18),
            padding: EdgeInsets.zero,
            constraints: const BoxConstraints.tightFor(width: 28, height: 28),
            style: IconButton.styleFrom(
              backgroundColor: scheme.surfaceContainerHigh,
              foregroundColor: scheme.onSurface,
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(9)),
            ),
          ),
        ),
        directory.when(
          loading: () => const Padding(
            padding: EdgeInsets.all(24),
            child: Center(child: CircularProgressIndicator()),
          ),
          error: (error, _) => EmptyView('目录加载失败：$error', icon: Icons.cloud_off),
          data: (data) => SettingsGroupCard(
            children: [
              for (final agent in data.agents)
                _AgentTile(
                  agent: agent,
                  item: appState?.catalog.byId(agent.id),
                  install: installs[agent.id],
                  userManaged: data.userIds.contains(agent.id),
                  builtin: data.builtinIds.contains(agent.id),
                  onOpen: () => Navigator.of(context).push(AgentSettingsPage.route(agent.id)),
                  onEdit: () => editAgentFlow(context, ref, agent),
                  onRemove: () => removeAgentFlow(context, ref, agent, builtin: data.builtinIds.contains(agent.id)),
                  onInstall: () => _install(context, ref, agent),
                ),
            ],
          ),
        ),
      ],
    );
  }

  // 未安装但有一键安装通道（钉版本 npm 包）的 Agent：行尾「安装」直接跑，无确认
  Future<void> _install(BuildContext context, WidgetRef ref, AgentEntry agent) async {
    final item = ref.read(appStateProvider).value?.catalog.byId(agent.id);
    if (item != null) await installAgentWithNotice(context, ref, item);
  }
}

class _AgentTile extends StatelessWidget {
  const _AgentTile({
    required this.agent,
    required this.item,
    required this.install,
    required this.userManaged,
    required this.builtin,
    required this.onOpen,
    required this.onEdit,
    required this.onRemove,
    required this.onInstall,
  });

  final AgentEntry agent;
  final CatalogItem? item;
  final AgentInstallProgress? install;
  final bool userManaged;
  final bool builtin;
  final VoidCallback onOpen;
  final VoidCallback onEdit;
  final VoidCallback onRemove;
  final VoidCallback onInstall;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final available = item?.available ?? false;
    final installable = item?.installable ?? false;
    final command = [agent.command, ...agent.args].join(' ');
    final kindLabel = agentKindLabel(agent.kind);
    return InkWell(
      key: ValueKey('agent-row-${agent.id}'),
      borderRadius: BorderRadius.circular(14),
      onTap: onOpen,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 8, 4, 8),
        child: Row(
          children: [
            AgentIcon(agentId: agent.id, kind: agent.kind, size: 24),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Row(
                    children: [
                      Flexible(
                        child: Text(
                          agent.label,
                          style: TextStyle(fontSize: 15, height: 1.4, color: scheme.onSurface),
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                      const SizedBox(width: 6),
                      Tooltip(
                        message: available ? '可用' : '未检测到 CLI',
                        child: Icon(
                          Icons.circle,
                          size: 8,
                          color: available ? AppStatusColors.of(context).ok : scheme.error,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 2),
                  Text(
                    [if (agent.id != agent.kind) agent.id, kindLabel, command].join(' · '),
                    style: TextStyle(fontSize: 12, height: 1.45, color: scheme.onSurfaceVariant),
                    overflow: TextOverflow.ellipsis,
                  ),
                ],
              ),
            ),
            InstallProgressGlyph(agentId: agent.id, label: agent.label, progress: install),
            if (!available && installable && install?.running != true)
              TextButton(onPressed: onInstall, child: const Text('安装')),
            PopupMenuButton<String>(
              tooltip: 'Agent 操作',
              iconSize: 18,
              padding: EdgeInsets.zero,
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
