import 'package:material_ui/material_ui.dart';

import '../../client/dto.dart';
import '../common/widgets.dart';
import '../shell/sidebar_frame.dart';
import 'bot_overview.dart';
import 'bot_tile.dart';
import 'list_groups.dart';

/// 对话页侧栏：飞书式机器人消息列表（头像 + 名称 + 「机器人」标签 + 预览 + 时间 + 未读）
class AgentsSidebar extends StatefulWidget {
  const AgentsSidebar({
    required this.workspaces,
    required this.conversations,
    required this.dshSessions,
    required this.selectedWorkspaceId,
    required this.onSelectWorkspace,
    required this.onAddBot,
    this.pendingRequests = const {},
    super.key,
  });

  final List<WorkspaceRecord> workspaces;
  final List<ConversationRecord> conversations;
  final List<SessionSummary> dshSessions;
  final String? selectedWorkspaceId;
  final void Function(String id) onSelectWorkspace;
  final VoidCallback onAddBot;
  final Map<String, int> pendingRequests;

  @override
  State<AgentsSidebar> createState() => _AgentsSidebarState();
}

class _AgentsSidebarState extends State<AgentsSidebar> {
  final _searchController = TextEditingController();
  String _query = '';
  ConversationFilter _filter = ConversationFilter.all;

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  void _clearQuery() {
    _searchController.clear();
    setState(() => _query = '');
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final filter = _filter;
    final summaries = buildBotSummaries(
      widget.workspaces,
      widget.conversations,
      dshSessions: widget.dshSessions,
      pendingRequests: widget.pendingRequests,
      filter: filter,
      query: _query,
    );
    final noBots = widget.workspaces.isEmpty;
    return WorkbenchSidebar(
      onAddBot: widget.onAddBot,
      child: Column(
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
          Expanded(
            child: summaries.isEmpty
                ? EmptyView(
                    noBots ? '还没有机器人' : '没有匹配的机器人',
                    icon: noBots ? Icons.smart_toy_outlined : Icons.search_off,
                  )
                : ListView(
                    padding: const EdgeInsets.fromLTRB(8, 2, 8, 8),
                    children: [
                      for (final summary in summaries)
                        BotTile(
                          summary: summary,
                          selected: summary.workspace.id == widget.selectedWorkspaceId,
                          onTap: () => widget.onSelectWorkspace(summary.workspace.id),
                        ),
                    ],
                  ),
          ),
        ],
      ),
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
