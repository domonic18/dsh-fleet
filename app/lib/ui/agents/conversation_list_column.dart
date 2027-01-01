import 'package:material_ui/material_ui.dart';

import '../../client/dto.dart';
import '../../state/session_selection.dart';
import '../common/panel_toggle.dart';
import '../shell/sidebar_frame.dart';
import 'bot_overview.dart';
import 'conversation_rows.dart';
import 'native_claude_section.dart';

/// 对话页侧栏右列：选中机器人的会话列表（头部机器人名 + 条数 + 新建对话）；
/// 行序由 BotSummary.entries 给定（置顶对话 → 置顶 DSH 会话 → 其余对话 → 其余 DSH 会话），选中的空草稿排最前
class ConversationListColumn extends StatelessWidget {
  const ConversationListColumn({
    required this.summary,
    required this.selection,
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
  // 生效选中：会话行据此判断自己是否选中
  final SessionRef selection;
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
    final draft =
        selectedDraft != null && selectedDraft!.workspaceId == workspace?.id
        ? selectedDraft
        : null;
    final entries = summary?.entries ?? const <SessionEntry>[];
    final count = entries.length + (draft == null ? 0 : 1);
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
                          style: theme.textTheme.labelSmall?.copyWith(
                            fontSize: 12,
                            color: scheme.onSurfaceVariant,
                            fontWeight: FontWeight.w600,
                            letterSpacing: 0.8,
                          ),
                        )
                      : Row(
                          children: [
                            Flexible(
                              child: Text(
                                workspace.name,
                                style: theme.textTheme.bodyMedium?.copyWith(
                                  fontSize: 13,
                                  fontWeight: FontWeight.w600,
                                ),
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                            if (count > 0) ...[
                              const SizedBox(width: 5),
                              Text(
                                '· $count',
                                style: theme.textTheme.labelSmall?.copyWith(
                                  fontSize: 12,
                                  color: scheme.onSurfaceVariant,
                                ),
                              ),
                            ],
                          ],
                        ),
                ),
                if (workspace != null && onCreateConversation != null)
                  SidebarIconButton(
                    icon: Icons.add_rounded,
                    tooltip: '新建对话',
                    onPressed: onCreateConversation!,
                  ),
                PanelToggleButton(
                  side: PanelSide.right,
                  tooltip: '收起会话列表',
                  onPressed: onCollapse,
                ),
              ],
            ),
          ),
        ),
        Expanded(
          child: workspace == null
              ? const SizedBox.shrink()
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
                    if (draft == null && entries.isEmpty)
                      Padding(
                        padding: const EdgeInsets.fromLTRB(10, 6, 10, 6),
                        child: Text(
                          '还没有对话',
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: scheme.onSurfaceVariant,
                          ),
                        ),
                      ),
                    for (final entry in entries)
                      switch (entry) {
                        ConversationEntry(:final record) => _conversationRow(
                          record,
                        ),
                        DshEntry(:final session) => _sessionRow(session),
                      },
                    NativeClaudeSection(
                      key: ValueKey('native-claude-${workspace.id}'),
                      workspace: workspace,
                      onSelectConversation: onSelectConversation,
                    ),
                  ],
                ),
        ),
      ],
    );
  }

  Widget _conversationRow(ConversationRecord item) => ConversationRow(
    conversation: item,
    agentLabel: agentLabels[item.agentId],
    deviceName: summary?.workspace.deviceName,
    selected: selection.selectsConversation(item.id),
    onTap: () => onSelectConversation(item.id),
    onDeleted: onConversationDeleted,
    onRestored: onConversationRestored,
  );

  Widget _sessionRow(SessionSummary item) => DshSessionRow(
    session: item,
    selected: selection.selectsSession(item.sessionId),
    onTap: () => onSelectSession(item.sessionId),
  );
}
