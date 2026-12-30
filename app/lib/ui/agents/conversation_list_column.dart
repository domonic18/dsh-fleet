import 'package:material_ui/material_ui.dart';

import '../../client/dto.dart';
import '../common/panel_toggle.dart';
import '../shell/sidebar_frame.dart';
import 'bot_overview.dart';
import 'conversation_rows.dart';

/// 对话页侧栏右列：选中机器人的会话列表（头部机器人名 + 条数 + 新建对话，
/// 行序 选中草稿 → 置顶对话 → 置顶 DSH 会话 → 其余对话 → 其余 DSH 会话）
class ConversationListColumn extends StatelessWidget {
  const ConversationListColumn({
    required this.summary,
    required this.selectedConversationId,
    required this.selectedSessionId,
    required this.selectedDraft,
    required this.agentLabels,
    required this.onSelectConversation,
    required this.onSelectSession,
    required this.onConversationDeleted,
    required this.onCollapse,
    this.onCreateConversation,
    this.onConversationRestored,
    super.key,
  });

  // 选中的机器人（null = 还没有机器人 / 未选中）
  final BotSummary? summary;
  final String? selectedConversationId;
  final String? selectedSessionId;
  // 选中的空草稿：列表天然不含草稿，这里常显在会话列最前
  final ConversationRecord? selectedDraft;
  final Map<String, String> agentLabels;

  final void Function(String id) onSelectConversation;
  final void Function(String sessionId) onSelectSession;
  final void Function(String id) onConversationDeleted;
  // 收起会话列（会话列头右侧的面板钮）
  final VoidCallback onCollapse;
  final VoidCallback? onCreateConversation;
  final void Function(String id)? onConversationRestored;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final workspace = summary?.workspace;
    final draft = selectedDraft != null && selectedDraft!.workspaceId == workspace?.id ? selectedDraft : null;
    final conversations = summary?.conversations ?? const <ConversationRecord>[];
    final sessions = summary?.sessions ?? const <SessionSummary>[];
    final count = conversations.length + sessions.length + (draft == null ? 0 : 1);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 4, 6, 2),
          child: SizedBox(
            height: 28,
            child: Row(
              children: [
                Expanded(
                  child: workspace == null
                      ? Text(
                          '会话',
                          style: theme.textTheme.labelSmall?.copyWith(fontSize: 12, color: scheme.onSurfaceVariant, fontWeight: FontWeight.w600, letterSpacing: 0.8),
                        )
                      : Row(
                          children: [
                            Flexible(
                              child: Text(
                                workspace.name,
                                style: theme.textTheme.bodyMedium?.copyWith(fontSize: 13, fontWeight: FontWeight.w600),
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                            if (count > 0) ...[
                              const SizedBox(width: 5),
                              Text('· $count', style: theme.textTheme.labelSmall?.copyWith(fontSize: 12, color: scheme.onSurfaceVariant)),
                            ],
                          ],
                        ),
                ),
                if (workspace != null && onCreateConversation != null)
                  SidebarIconButton(icon: Icons.add_rounded, tooltip: '新建对话', onPressed: onCreateConversation!),
                PanelToggleButton(side: PanelSide.right, tooltip: '收起会话列表', onPressed: onCollapse),
              ],
            ),
          ),
        ),
        Expanded(
          child: workspace == null
              ? const SizedBox.shrink()
              : draft == null && conversations.isEmpty && sessions.isEmpty
              ? ListView(
                  padding: const EdgeInsets.fromLTRB(4, 2, 4, 8),
                  children: [
                    Padding(
                      padding: const EdgeInsets.fromLTRB(10, 6, 10, 6),
                      child: Text('还没有对话', style: theme.textTheme.bodySmall?.copyWith(color: scheme.onSurfaceVariant)),
                    ),
                  ],
                )
              : ListView(
                  padding: const EdgeInsets.fromLTRB(4, 2, 4, 8),
                  children: [
                    if (draft != null)
                      ConversationRow(
                        key: ValueKey('draft-${draft.id}'),
                        conversation: draft,
                        agentLabel: agentLabels[draft.agentId],
                        selected: true,
                        onTap: () => onSelectConversation(draft.id),
                        onDeleted: onConversationDeleted,
                        onRestored: onConversationRestored,
                      ),
                    for (final item in conversations.where((item) => item.pinned == true)) _conversationRow(item),
                    for (final item in sessions.where((item) => item.pinned == true)) _sessionRow(item),
                    for (final item in conversations.where((item) => item.pinned != true)) _conversationRow(item),
                    for (final item in sessions.where((item) => item.pinned != true)) _sessionRow(item),
                  ],
                ),
        ),
      ],
    );
  }

  Widget _conversationRow(ConversationRecord item) => ConversationRow(
    conversation: item,
    agentLabel: agentLabels[item.agentId],
    selected: item.id == selectedConversationId,
    onTap: () => onSelectConversation(item.id),
    onDeleted: onConversationDeleted,
    onRestored: onConversationRestored,
  );

  Widget _sessionRow(SessionSummary item) =>
      DshSessionRow(session: item, selected: item.sessionId == selectedSessionId, onTap: () => onSelectSession(item.sessionId));
}
