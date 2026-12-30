import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../client/dto.dart';
import '../common/panel_toggle.dart';
import '../shell/sidebar_frame.dart';
import 'bot_actions.dart';
import 'bot_avatar.dart';
import 'conversation_list.dart';

/// 中间对话区的左侧面板：当前机器人的对话/DSH 会话列表 + 机器人操作（由头部「对话列表」图标开合）
class ConversationPanel extends ConsumerWidget {
  const ConversationPanel({
    required this.workspace,
    required this.conversations,
    required this.dshSessions,
    required this.selectedConversationId,
    required this.selectedSessionId,
    required this.agentLabels,
    required this.workspacePaths,
    required this.home,
    required this.onSelectConversation,
    required this.onSelectSession,
    required this.onConversationDeleted,
    this.onConversationRestored,
    required this.onCreateConversation,
    required this.onClose,
    super.key,
  });

  final WorkspaceRecord workspace;
  final List<ConversationRecord> conversations;
  final List<SessionSummary> dshSessions;
  final String? selectedConversationId;
  final String? selectedSessionId;
  final Map<String, String> agentLabels;
  final Map<String, String> workspacePaths;
  final String home;
  final void Function(String id) onSelectConversation;
  final void Function(String sessionId) onSelectSession;
  final void Function(String id) onConversationDeleted;
  final void Function(String id)? onConversationRestored;
  final void Function(String workspaceId) onCreateConversation;
  final VoidCallback onClose;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return SizedBox(
      width: sidebarWidth,
      child: Material(
        color: scheme.surfaceContainerLowest,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(14, 10, 6, 8),
              child: Row(
                children: [
                  BotAvatar.forBot(workspace, size: 22),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      workspace.name,
                      style: theme.textTheme.bodyMedium?.copyWith(fontSize: 14, fontWeight: FontWeight.w600),
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  SidebarIconButton(
                    icon: Icons.add_rounded,
                    tooltip: '新建对话',
                    onPressed: () => onCreateConversation(workspace.id),
                  ),
                  PopupMenuButton<String>(
                    tooltip: '机器人操作',
                    padding: EdgeInsets.zero,
                    onSelected: (action) => handleBotAction(context, ref, workspace, action),
                    itemBuilder: (context) => botActionMenuItems(workspace),
                    child: SizedBox(
                      width: 28,
                      height: 28,
                      child: Center(child: Icon(Icons.more_horiz_rounded, size: 17, color: scheme.onSurfaceVariant)),
                    ),
                  ),
                  PanelToggleButton(side: PanelSide.left, tooltip: '收起对话列表', onPressed: onClose),
                ],
              ),
            ),
            const SidebarHairline(),
            Expanded(
              child: ConversationList(
                conversations: conversations,
                selectedId: selectedConversationId,
                onSelect: onSelectConversation,
                onDeleted: onConversationDeleted,
                onRestored: onConversationRestored,
                agentLabel: (agentId) => agentLabels[agentId],
                workspacePaths: workspacePaths,
                home: home,
                dshSessions: dshSessions,
                selectedSessionId: selectedSessionId,
                onSelectSession: onSelectSession,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
