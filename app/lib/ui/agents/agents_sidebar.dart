import 'package:material_ui/material_ui.dart';

import '../../client/dto.dart';
import '../common/widgets.dart';
import '../shell/sidebar_frame.dart';
import 'bot_group.dart';
import 'bot_overview.dart';
import 'list_groups.dart';

/// 对话页侧栏（orca 式合并列表）：搜索 + 筛选 chips + 机器人分组（组头可展开，组内嵌套对话 / DSH 会话行）
class AgentsSidebar extends StatefulWidget {
  const AgentsSidebar({
    required this.workspaces,
    required this.conversations,
    required this.dshSessions,
    required this.pendingRequests,
    required this.selectedWorkspaceId,
    required this.selectedConversationId,
    required this.selectedSessionId,
    required this.selectedDraft,
    required this.agentLabels,
    required this.onSelectWorkspace,
    required this.onSelectConversation,
    required this.onSelectSession,
    required this.onCreateConversation,
    required this.onAddBot,
    required this.onConversationDeleted,
    this.onConversationRestored,
    super.key,
  });

  final List<WorkspaceRecord> workspaces;
  final List<ConversationRecord> conversations;
  final List<SessionSummary> dshSessions;
  final Map<String, int> pendingRequests;
  final String? selectedWorkspaceId;
  final String? selectedConversationId;
  final String? selectedSessionId;
  // 选中的空草稿（列表天然不含），在其机器人组内常显
  final ConversationRecord? selectedDraft;
  final Map<String, String> agentLabels;

  final void Function(String id) onSelectWorkspace;
  final void Function(String id) onSelectConversation;
  final void Function(String sessionId) onSelectSession;
  final void Function(String workspaceId) onCreateConversation;
  final VoidCallback onAddBot;
  final void Function(String id) onConversationDeleted;
  final void Function(String id)? onConversationRestored;

  @override
  State<AgentsSidebar> createState() => _AgentsSidebarState();
}

class _AgentsSidebarState extends State<AgentsSidebar> {
  final _searchController = TextEditingController();
  String _query = '';
  ConversationFilter _filter = ConversationFilter.all;
  // 用户手动开合的覆盖；没动过的组跟随选中机器人展开，搜索时全部展开
  final _expanded = <String, bool>{};

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  void _clearQuery() {
    _searchController.clear();
    setState(() => _query = '');
  }

  bool _isExpanded(String workspaceId) =>
      _query.trim().isNotEmpty || (_expanded[workspaceId] ?? workspaceId == widget.selectedWorkspaceId);

  // 点组头 = 展开并选中该机器人（最近对话随之显示）
  void _selectWorkspace(String id) {
    setState(() => _expanded[id] = true);
    widget.onSelectWorkspace(id);
  }

  // 搜索时组内行按标题 / Agent / cwd 过滤；组匹配但行无命中则显示全部行
  List<T> _filterRows<T>(List<T> items, bool Function(T item) hit) {
    if (_query.trim().isEmpty) return items;
    final hits = items.where(hit).toList();
    return hits.isEmpty ? items : hits;
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final filter = _filter;
    final query = _query.trim().toLowerCase();
    final summaries = buildBotSummaries(
      widget.workspaces,
      widget.conversations,
      dshSessions: widget.dshSessions,
      pendingRequests: widget.pendingRequests,
      filter: filter,
      query: _query,
    );
    final noBots = widget.workspaces.isEmpty;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 8, 12, 4),
          child: TextField(
            controller: _searchController,
            style: theme.textTheme.bodySmall,
            textAlignVertical: TextAlignVertical.center,
            decoration: InputDecoration(
              hintText: '搜索机器人',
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
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 6, 12, 4),
          child: SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: [
                for (final (i, entry) in conversationFilterLabels.entries.indexed) ...[
                  if (i > 0) const SizedBox(width: 4),
                  _FilterChip(
                    label: entry.value,
                    selected: entry.key == filter,
                    onTap: () => setState(() => _filter = entry.key),
                  ),
                ],
              ],
            ),
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(10, 4, 6, 2),
          child: Row(
            children: [
              Text(
                '机器人 · ${widget.workspaces.length}',
                style: theme.textTheme.labelSmall?.copyWith(
                  fontSize: 12,
                  color: scheme.onSurfaceVariant,
                  fontWeight: FontWeight.w600,
                  letterSpacing: 0.8,
                ),
              ),
              const Spacer(),
              SidebarIconButton(icon: Icons.add_rounded, tooltip: '创建机器人', onPressed: widget.onAddBot),
            ],
          ),
        ),
        Expanded(
          child: summaries.isEmpty
              ? EmptyView(noBots ? '还没有机器人' : '没有匹配的机器人', icon: noBots ? Icons.smart_toy_outlined : Icons.search_off)
              : ListView(
                  padding: const EdgeInsets.fromLTRB(4, 2, 4, 8),
                  children: [
                    for (final summary in summaries)
                      BotGroup(
                        summary: summary,
                        expanded: _isExpanded(summary.workspace.id),
                        selected: summary.workspace.id == widget.selectedWorkspaceId,
                        conversations: _filterRows(
                          summary.conversations,
                          (item) =>
                              conversationTitle(item).toLowerCase().contains(query) ||
                              (widget.agentLabels[item.agentId] ?? '').toLowerCase().contains(query) ||
                              summary.workspace.path.toLowerCase().contains(query),
                        ),
                        sessions: _filterRows(
                          summary.sessions,
                          (item) => sessionTitle(item).toLowerCase().contains(query) || (item.cwd ?? '').toLowerCase().contains(query),
                        ),
                        selectedConversationId: widget.selectedConversationId,
                        selectedSessionId: widget.selectedSessionId,
                        selectedDraft: summary.workspace.id == widget.selectedDraft?.workspaceId ? widget.selectedDraft : null,
                        agentLabels: widget.agentLabels,
                        onSelect: () => _selectWorkspace(summary.workspace.id),
                        onToggle: () => setState(() => _expanded[summary.workspace.id] = !_isExpanded(summary.workspace.id)),
                        onSelectConversation: widget.onSelectConversation,
                        onSelectSession: widget.onSelectSession,
                        onCreateConversation: () => widget.onCreateConversation(summary.workspace.id),
                        onConversationDeleted: widget.onConversationDeleted,
                        onConversationRestored: widget.onConversationRestored,
                      ),
                  ],
                ),
        ),
      ],
    );
  }
}

class _FilterChip extends StatelessWidget {
  const _FilterChip({required this.label, required this.selected, required this.onTap});

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Semantics(
      button: true,
      selected: selected,
      label: label,
      excludeSemantics: true,
      child: Material(
        color: selected ? scheme.onSurface : scheme.onSurface.withValues(alpha: 0.06),
        shape: const StadiumBorder(),
        child: InkWell(
          customBorder: const StadiumBorder(),
          onTap: onTap,
          child: SizedBox(
            height: 26,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 10),
              child: Center(
                child: Text(
                  label,
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
                    color: selected ? scheme.surface : scheme.onSurfaceVariant,
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
