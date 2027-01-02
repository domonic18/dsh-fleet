import 'package:material_ui/material_ui.dart';

import '../../client/dto.dart';
import '../common/page_frame.dart';
import '../common/settings_kit.dart';
import 'agent_icons.dart';
import 'settings/agent_labels.dart';

/// 远程主机上的 Agent：目录只读（代理拒绝远端目录写操作），只展示合并状态里的目录项
class RemoteAgentView extends StatelessWidget {
  const RemoteAgentView({required this.item, required this.deviceName, super.key});

  final CatalogItem item;
  final String deviceName;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final rows = [
      ('类型', agentKindLabel(item.kind)),
      ('启动命令', item.path ?? (item.available ? '未检测到' : '未检测到启动命令')),
      if (item.version != null && item.version!.isNotEmpty) ('版本', item.version!),
      if (item.source != null && item.source!.isNotEmpty) ('安装来源', item.source!),
    ];
    return PushedPage(
      child: Align(
        alignment: Alignment.topCenter,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: settingsContentMaxWidth),
          child: ListView(
            padding: const EdgeInsets.fromLTRB(24, 64, 24, 40),
            children: [
              PageHero(
                leading: HeroTile(
                  child: AgentIcon(agentId: item.id, kind: item.kind, size: 40),
                ),
                title: item.label,
                subtitle: Text('远程主机「$deviceName」', style: theme.textTheme.bodySmall),
              ),
              SettingsGroupCard(
                children: [
                  for (final (label, value) in rows)
                    ListTile(
                      dense: true,
                      title: Text(label, style: theme.textTheme.labelSmall),
                      subtitle: Text(value),
                    ),
                ],
              ),
              const SizedBox(height: 12),
              Text('这台主机上的 Agent 目录只读：安装、默认模型与权限请到「$deviceName」上修改。', style: theme.textTheme.labelSmall),
            ],
          ),
        ),
      ),
    );
  }
}
