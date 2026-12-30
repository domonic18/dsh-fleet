import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../client/dto.dart';
import '../shell/sidebar_frame.dart';
import 'bot_actions.dart';
import 'bot_avatar.dart';
import 'bot_overview.dart';
import 'conversation_rows.dart';

const _rowIndent = 24.0;

/// 侧栏机器人分组：组头（chevron + 头像 + 名称 + 未读 + 时间，折叠时第二行是预览）+ 展开后的对话 / DSH 会话行
class BotGroup extends StatelessWidget {
  const BotGroup({
    required this.summary,
    required this.expanded,
    required this.selected,
    required this.conversations,
    required this.sessions,
    required this.selectedConversationId,
    required this.selectedSessionId,
    required this.selectedDraft,
    required this.agentLabels,
    required this.onSelect,
    required this.onToggle,
    required this.onSelectConversation,
    required this.onSelectSession,
    required this.onCreateConversation,
    required this.onConversationDeleted,
    this.onConversationRestored,
    super.key,
  });

  final BotSummary summary;
  final bool expanded;
  // 该机器人是当前选中：组头高亮；展开或选中时组头右侧露出新建 / 操作按钮
  final bool selected;
  // 搜索过滤后的行（无命中时由侧栏回退成全部）
  final List<ConversationRecord> conversations;
  final List<SessionSummary> sessions;
  final String? selectedConversationId;
  final String? selectedSessionId;
  // 选中的空草稿：列表天然不含草稿，这里常显在组内最前
  final ConversationRecord? selectedDraft;
  final Map<String, String> agentLabels;

  final VoidCallback onSelect;
  final VoidCallback onToggle;
  final void Function(String id) onSelectConversation;
  final void Function(String sessionId) onSelectSession;
  final VoidCallback onCreateConversation;
  final void Function(String id) onConversationDeleted;
  final void Function(String id)? onConversationRestored;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [_Header(group: this), if (expanded) ..._rows()],
    );
  }

  // 组内顺序：选中草稿 → 置顶对话 → 置顶 DSH 会话 → 其余对话 → 其余 DSH 会话
  List<Widget> _rows() {
    final draft = selectedDraft;
    if (draft == null && conversations.isEmpty && sessions.isEmpty) return const [_EmptyRow()];
    return [
      if (draft != null)
        _row(
          ConversationRow(
            key: ValueKey('draft-${draft.id}'),
            conversation: draft,
            agentLabel: agentLabels[draft.agentId],
            selected: true,
            onTap: () => onSelectConversation(draft.id),
            onDeleted: onConversationDeleted,
            onRestored: onConversationRestored,
          ),
        ),
      for (final item in conversations.where((item) => item.pinned == true)) _conversationRow(item),
      for (final item in sessions.where((item) => item.pinned == true)) _sessionRow(item),
      for (final item in conversations.where((item) => item.pinned != true)) _conversationRow(item),
      for (final item in sessions.where((item) => item.pinned != true)) _sessionRow(item),
    ];
  }

  Widget _conversationRow(ConversationRecord item) => _row(
    ConversationRow(
      conversation: item,
      agentLabel: agentLabels[item.agentId],
      selected: item.id == selectedConversationId,
      onTap: () => onSelectConversation(item.id),
      onDeleted: onConversationDeleted,
      onRestored: onConversationRestored,
    ),
  );

  Widget _sessionRow(SessionSummary item) => _row(
    DshSessionRow(session: item, selected: item.sessionId == selectedSessionId, onTap: () => onSelectSession(item.sessionId)),
  );

  Widget _row(Widget child) => Padding(padding: const EdgeInsets.only(left: _rowIndent), child: child);
}

class _Header extends ConsumerWidget {
  const _Header({required this.group});

  final BotGroup group;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final summary = group.summary;
    final workspace = summary.workspace;
    final expanded = group.expanded;
    final muted = theme.textTheme.labelSmall?.copyWith(color: scheme.onSurfaceVariant);
    return Padding(
      padding: const EdgeInsets.fromLTRB(4, 7, 4, 7),
      child: Material(
        color: group.selected ? scheme.primary.withValues(alpha: 0.14) : scheme.surface.withValues(alpha: 0),
        borderRadius: BorderRadius.circular(8),
        child: InkWell(
          borderRadius: BorderRadius.circular(8),
          onTap: group.onSelect,
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Tooltip(
                message: expanded ? '折叠' : '展开',
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: group.onToggle,
                  child: SizedBox(
                    width: 22,
                    height: 24,
                    child: Center(child: Icon(expanded ? Icons.expand_more_rounded : Icons.chevron_right_rounded, size: 16, color: scheme.onSurfaceVariant)),
                  ),
                ),
              ),
              const SizedBox(width: 2),
              BotAvatar.forBot(workspace, size: 24, status: summary.running ? 'running' : (summary.pending ? 'pending' : null)),
              const SizedBox(width: 8),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Row(
                            children: [
                              Flexible(
                                child: Text(
                                  workspace.name,
                                  style: theme.textTheme.bodyMedium?.copyWith(fontSize: 13, fontWeight: FontWeight.w600),
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                              if (workspace.pinned == true) ...[
                                const SizedBox(width: 4),
                                Icon(Icons.push_pin, size: 12, color: scheme.onSurfaceVariant),
                              ],
                              if (summary.unreadCount > 0) ...[const SizedBox(width: 5), UnreadBadge(count: summary.unreadCount)],
                            ],
                          ),
                        ),
                        if (summary.timeLabel.isNotEmpty) ...[const SizedBox(width: 6), Text(summary.timeLabel, style: muted)],
                      ],
                    ),
                    if (!expanded) ...[
                      const SizedBox(height: 3),
                      Text(
                        summary.preview.isEmpty ? '还没有对话' : summary.preview,
                        style: theme.textTheme.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ],
                  ],
                ),
              ),
              if (expanded || group.selected) ...[
                const SizedBox(width: 2),
                SidebarIconButton(icon: Icons.add_rounded, tooltip: '新建对话', onPressed: group.onCreateConversation),
                PopupMenuButton<String>(
                  tooltip: '机器人操作',
                  iconSize: 17,
                  padding: EdgeInsets.zero,
                  style: compactMenuButtonStyle,
                  onSelected: (action) => handleBotAction(context, ref, workspace, action),
                  itemBuilder: (context) => botActionMenuItems(workspace),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _EmptyRow extends StatelessWidget {
  const _EmptyRow();

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(left: _rowIndent, top: 6, bottom: 6),
      child: SizedBox(
        height: 24,
        child: Align(
          alignment: Alignment.centerLeft,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 6),
            child: Text('还没有对话', style: Theme.of(context).textTheme.bodySmall?.copyWith(color: Theme.of(context).colorScheme.onSurfaceVariant)),
          ),
        ),
      ),
    );
  }
}

/// 未读条数徽标（>99 显示 99+）
class UnreadBadge extends StatelessWidget {
  const UnreadBadge({required this.count, super.key});

  final int count;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Semantics(
      label: '未读 $count 条',
      child: Container(
        constraints: const BoxConstraints(minWidth: 16),
        height: 16,
        padding: const EdgeInsets.symmetric(horizontal: 4),
        decoration: BoxDecoration(color: scheme.error, borderRadius: BorderRadius.circular(8)),
        child: Center(
          child: Text(
            count > 99 ? '99+' : '$count',
            style: TextStyle(fontSize: 10, height: 1.1, fontWeight: FontWeight.w700, color: scheme.onError),
          ),
        ),
      ),
    );
  }
}
