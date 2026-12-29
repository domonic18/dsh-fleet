import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../client/dto.dart';
import '../../state/app_state.dart';
import '../../state/conversation.dart';
import '../../state/dsh_state.dart';
import '../common/guard.dart';
import '../common/widgets.dart';
import 'agent_icons.dart';
import 'conversation_actions.dart';
import 'list_groups.dart';
import 'session_actions.dart';

class ConversationList extends ConsumerStatefulWidget {
  const ConversationList({
    required this.conversations,
    required this.selectedId,
    required this.onSelect,
    required this.onDeleted,
    this.onRestored,
    this.agentLabel,
    this.workspacePaths = const {},
    this.home = '',
    this.nativeSessions = const [],
    this.selectedNativeId,
    this.onSelectNative,
    this.filter = ConversationFilter.all,
    this.pendingRequests = const {},
    super.key,
  });

  final List<ConversationRecord> conversations;
  final String? selectedId;
  final void Function(String id) onSelect;
  final void Function(String id) onDeleted;
  // 撤销删除后回传对话 id，页面据此恢复选中
  final void Function(String id)? onRestored;
  // 目录里查不到 Agent（已删条目）返回 null，副标题只显示时间
  final String? Function(String agentId)? agentLabel;
  final Map<String, String> workspacePaths;
  final String home;
  final List<SessionSummary> nativeSessions;
  final String? selectedNativeId;
  final void Function(String sessionId)? onSelectNative;
  // 非「全部」时原生会话整段隐藏（宿主列表没有对应的运行/待确认信息）
  final ConversationFilter filter;
  final Map<String, int> pendingRequests;

  @override
  ConsumerState<ConversationList> createState() => _ConversationListState();
}

class _ConversationListState extends ConsumerState<ConversationList> {
  final _searchController = TextEditingController();
  String _query = '';

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  void _clearQuery() {
    _searchController.clear();
    setState(() => _query = '');
  }

  Future<void> _togglePin(ConversationRecord conversation) async {
    await guardApi(
      context,
      () => ref.read(appStateProvider.notifier).pinConversation(conversation.id, conversation.pinned != true),
    );
  }

  Future<void> _togglePinSession(SessionSummary session) async {
    await guardApi(
      context,
      () => ref.read(dshSessionsProvider.notifier).pinSession(session.sessionId, session.pinned != true),
    );
  }

  // 副标题：「今天 08:28 · Agent 名称」+ 工作目录第二行；都缺就不占行
  Widget? _subtitle(ConversationRecord conversation, TextStyle style) {
    final when = formatUpdatedLabel(conversation.updatedAt);
    final agent = widget.agentLabel?.call(conversation.agentId);
    final parts = [if (when.isNotEmpty) when, if (agent != null && agent.isNotEmpty) agent];
    final path = widget.workspacePaths[conversation.workspaceId];
    final dir = path == null || path.isEmpty ? null : abbreviateDir(path, widget.home);
    if (parts.isEmpty && dir == null) return null;
    final first = parts.isEmpty ? null : Text(parts.join(' · '), style: style, overflow: TextOverflow.ellipsis);
    if (dir == null) return first;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        ?first,
        Text(dir, style: style.copyWith(fontSize: 10.5), overflow: TextOverflow.ellipsis),
      ],
    );
  }

  Widget _conversationTile(ConversationRecord conversation, ThemeData theme, TextStyle subtitleStyle) {
    final scheme = theme.colorScheme;
    final hasDir = (widget.workspacePaths[conversation.workspaceId] ?? '').isNotEmpty;
    return ListTile(
      dense: true,
      contentPadding: const EdgeInsets.symmetric(horizontal: 10),
      selected: conversation.id == widget.selectedId,
      leading: _LeadingIcon(conversation: conversation, selected: conversation.id == widget.selectedId),
      title: Row(
        children: [
          if (conversation.unread) ...[
            Semantics(
              label: '未读',
              child: Container(
                width: 6,
                height: 6,
                decoration: BoxDecoration(color: scheme.primary, shape: BoxShape.circle),
              ),
            ),
            const SizedBox(width: 6),
          ],
          if (conversation.pinned == true) ...[
            Icon(Icons.push_pin, size: 12, color: scheme.onSurfaceVariant),
            const SizedBox(width: 4),
          ],
          Expanded(
            child: Text(
              conversationTitle(conversation),
              style: theme.textTheme.bodyMedium?.copyWith(fontSize: 13),
              overflow: TextOverflow.ellipsis,
            ),
          ),
        ],
      ),
      subtitle: _subtitle(conversation, subtitleStyle),
      isThreeLine: hasDir,
      trailing: PopupMenuButton<String>(
        tooltip: '对话操作',
        iconSize: 16,
        padding: EdgeInsets.zero,
        onSelected: (action) {
          if (action == 'pin') _togglePin(conversation);
          if (action == 'rename') renameConversationFlow(context, ref, conversation);
          if (action == 'delete') {
            deleteConversationFlow(
              context,
              ref,
              conversation,
              onDeleted: () => widget.onDeleted(conversation.id),
              onRestored: widget.onRestored == null ? null : () => widget.onRestored!(conversation.id),
            );
          }
        },
        itemBuilder: (context) => [
          PopupMenuItem(value: 'pin', child: Text(conversation.pinned == true ? '取消置顶' : '置顶')),
          const PopupMenuItem(value: 'rename', child: Text('重命名')),
          const PopupMenuItem(value: 'delete', child: Text('删除对话')),
        ],
      ),
      onTap: () => widget.onSelect(conversation.id),
    );
  }

  Widget _nativeTile(SessionSummary session, ThemeData theme) {
    final scheme = theme.colorScheme;
    final selected = session.sessionId == widget.selectedNativeId;
    final cwd = session.cwd;
    final titled = session.title != null && session.title!.isNotEmpty;
    final dir = cwd == null || cwd.isEmpty ? '引擎默认目录' : abbreviateDir(cwd, widget.home);
    return Semantics(
      selected: selected,
      child: Tooltip(
        message: dir,
        waitDuration: const Duration(milliseconds: 500),
        child: Material(
          color: selected ? scheme.primary.withValues(alpha: 0.16) : scheme.surface.withValues(alpha: 0),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: widget.onSelectNative == null ? null : () => widget.onSelectNative!(session.sessionId),
            child: SizedBox(
              height: 44,
              child: Padding(
                padding: const EdgeInsets.only(left: 12, right: 4),
                child: Row(
                  children: [
                    if (session.pinned == true) ...[
                      Icon(Icons.push_pin, size: 14, color: selected ? scheme.primary : scheme.onSurfaceVariant),
                      const SizedBox(width: 6),
                    ],
                    Expanded(
                      child: Text(
                        sessionTitle(session),
                        // copyWith(null) 保留主题字体：有标题走正文字体，回落短 id 时才用等宽
                        style: theme.textTheme.bodyMedium?.copyWith(
                          fontSize: titled ? 15 : 13.5,
                          height: 1.4,
                          fontFamily: titled ? null : 'monospace',
                          fontWeight: selected ? FontWeight.w600 : FontWeight.w400,
                          color: selected ? scheme.onSurface : scheme.onSurfaceVariant,
                        ),
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    PopupMenuButton<String>(
                      tooltip: '原生会话操作',
                      iconSize: 16,
                      padding: EdgeInsets.zero,
                      onSelected: (action) {
                        if (action == 'pin') _togglePinSession(session);
                        if (action == 'rename') renameSessionFlow(context, ref, session);
                        if (action == 'archive') archiveSessionFlow(context, ref, session);
                      },
                      itemBuilder: (context) => [
                        PopupMenuItem(value: 'pin', child: Text(session.pinned == true ? '取消置顶' : '置顶')),
                        const PopupMenuItem(value: 'rename', child: Text('重命名')),
                        const PopupMenuItem(value: 'archive', child: Text('归档会话')),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    // dsh-Go 风格平铺：不分日组，置顶在前其余按 updatedAt 倒序（沿用 buildSections 的过滤与排序）
    final sections = buildSections(
      widget.conversations,
      query: _query,
      filter: widget.filter,
      pendingRequests: widget.pendingRequests,
    );
    final conversations = [for (final section in sections) ...section.conversations];
    final query = _query.trim().toLowerCase();
    final visibleNatives = widget.filter == ConversationFilter.all ? sessionsPinnedFirst(widget.nativeSessions) : const <SessionSummary>[];
    final natives = query.isEmpty
        ? visibleNatives
        : visibleNatives
              .where(
                (session) =>
                    session.sessionId.toLowerCase().contains(query) ||
                    (session.title?.toLowerCase().contains(query) ?? false) ||
                    (session.cwd?.toLowerCase().contains(query) ?? false),
              )
              .toList();
    final subtitleStyle = theme.textTheme.labelSmall?.copyWith(color: scheme.onSurfaceVariant) ?? TextStyle(fontSize: 11, color: scheme.onSurfaceVariant);
    final isEmpty = conversations.isEmpty && natives.isEmpty;
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 6, 12, 4),
          child: TextField(
            controller: _searchController,
            style: theme.textTheme.bodySmall,
            textAlignVertical: TextAlignVertical.center,
            decoration: InputDecoration(
              hintText: '搜索对话',
              hintStyle: theme.textTheme.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
              isDense: true,
              constraints: const BoxConstraints.tightFor(height: 34),
              contentPadding: const EdgeInsets.symmetric(vertical: 8),
              filled: true,
              fillColor: scheme.surfaceContainerLow,
              prefixIcon: Icon(Icons.search, size: 15, color: scheme.onSurfaceVariant),
              prefixIconConstraints: const BoxConstraints(minWidth: 30, minHeight: 34),
              suffixIcon: _query.isEmpty
                  ? null
                  : Tooltip(
                      message: '清除搜索',
                      child: InkWell(
                        customBorder: const CircleBorder(),
                        onTap: _clearQuery,
                        child: Icon(Icons.close, size: 14, color: scheme.onSurfaceVariant),
                      ),
                    ),
              suffixIconConstraints: const BoxConstraints(minWidth: 28, minHeight: 34),
              border: OutlineInputBorder(borderSide: BorderSide.none, borderRadius: BorderRadius.circular(9)),
            ),
            onChanged: (value) => setState(() => _query = value),
          ),
        ),
        Expanded(
          child: isEmpty
              ? EmptyView(
                  widget.conversations.isEmpty && widget.nativeSessions.isEmpty ? '暂无对话' : '没有匹配的对话',
                  icon: widget.conversations.isEmpty && widget.nativeSessions.isEmpty ? Icons.forum_outlined : Icons.search_off,
                )
              : ListView(
                  padding: const EdgeInsets.fromLTRB(8, 2, 8, 8),
                  children: [
                    for (final conversation in conversations) _conversationTile(conversation, theme, subtitleStyle),
                    if (natives.isNotEmpty) ...[
                      const SectionLabel('原生会话'),
                      for (final session in natives) _nativeTile(session, theme),
                    ],
                  ],
                ),
        ),
      ],
    );
  }
}

// 选中对话以 SSE 实时状态为准（列表快照只在动作后刷新），其余用快照里的 status
class _LeadingIcon extends ConsumerWidget {
  const _LeadingIcon({required this.conversation, required this.selected});

  final ConversationRecord conversation;
  final bool selected;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final live = selected
        ? ref.watch(conversationProvider(conversation.id).select((state) => state?.conversation?.status))
        : null;
    return AgentIcon(
      agentId: conversation.agentId,
      kind: conversation.kind,
      running: (live ?? conversation.status) == 'running',
    );
  }
}
