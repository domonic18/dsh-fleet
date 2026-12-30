import 'package:material_ui/material_ui.dart';

import '../../client/dto.dart';
import '../common/panel_toggle.dart';
import '../common/widgets.dart';
import '../shell/sidebar_frame.dart';
import 'bot_overview.dart';
import 'bot_row.dart';
import 'conversation_list_column.dart';
import 'list_groups.dart';

/// 对话页侧栏（两列并排）：左列机器人过滤列表（搜索 + 筛选 chips + 机器人行），右列选中机器人的会话列表
class AgentsSidebar extends StatefulWidget {
  const AgentsSidebar({
    required this.conversationCollapsed,
    required this.onToggleConversationColumn,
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

  // 会话列（第二列）默认收起；收起时只渲染机器人列，机器人列头露「展开会话列表」钮
  final bool conversationCollapsed;
  final VoidCallback onToggleConversationColumn;

  final List<WorkspaceRecord> workspaces;
  final List<ConversationRecord> conversations;
  final List<SessionSummary> dshSessions;
  final Map<String, int> pendingRequests;
  final String? selectedWorkspaceId;
  final String? selectedConversationId;
  final String? selectedSessionId;
  // 选中的空草稿（列表天然不含），在会话列最前常显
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
    final summaries = buildBotSummaries(
      widget.workspaces,
      widget.conversations,
      dshSessions: widget.dshSessions,
      pendingRequests: widget.pendingRequests,
      filter: _filter,
      query: _query,
    );
    final selected = widget.workspaces.where((item) => item.id == widget.selectedWorkspaceId).firstOrNull;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SidePanel(width: botColumnWidth, child: _buildBotColumn(context, summaries, selected?.id)),
        if (!widget.conversationCollapsed) ...[
          const VerticalDivider(width: shellDividerWidth),
          SidePanel(
            child: ConversationListColumn(
              summary: selected == null
                  ? null
                  : buildBotSummary(selected, widget.conversations, dshSessions: widget.dshSessions, pendingRequests: widget.pendingRequests),
              selectedConversationId: widget.selectedConversationId,
              selectedSessionId: widget.selectedSessionId,
              selectedDraft: widget.selectedDraft,
              agentLabels: widget.agentLabels,
              onSelectConversation: widget.onSelectConversation,
              onSelectSession: widget.onSelectSession,
              onConversationDeleted: widget.onConversationDeleted,
              onConversationRestored: widget.onConversationRestored,
              onCreateConversation: selected == null ? null : () => widget.onCreateConversation(selected.id),
              onCollapse: widget.onToggleConversationColumn,
            ),
          ),
        ],
      ],
    );
  }

  Widget _buildBotColumn(BuildContext context, List<BotSummary> summaries, String? selectedWorkspaceId) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final noBots = widget.workspaces.isEmpty;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(10, 4, 6, 2),
          child: SizedBox(
            height: 28,
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    '机器人 · ${widget.workspaces.length}',
                    style: theme.textTheme.labelSmall?.copyWith(
                      fontSize: 12,
                      color: scheme.onSurfaceVariant,
                      fontWeight: FontWeight.w600,
                      letterSpacing: 0.8,
                    ),
                  ),
                ),
                SidebarIconButton(icon: Icons.add_rounded, tooltip: '创建机器人', onPressed: widget.onAddBot),
                if (widget.conversationCollapsed)
                  PanelToggleButton(side: PanelSide.right, tooltip: '展开会话列表', onPressed: widget.onToggleConversationColumn),
              ],
            ),
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(10, 6, 10, 2),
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
              prefixIconConstraints: const BoxConstraints(minWidth: 28, minHeight: 34),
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
              suffixIconConstraints: const BoxConstraints(minWidth: 26, minHeight: 34),
              border: OutlineInputBorder(borderSide: BorderSide.none, borderRadius: BorderRadius.circular(9)),
            ),
            onChanged: (value) => setState(() => _query = value),
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(10, 4, 10, 2),
          child: SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: [
                for (final (i, entry) in conversationFilterLabels.entries.indexed) ...[
                  if (i > 0) const SizedBox(width: 4),
                  _FilterChip(
                    label: entry.value,
                    selected: entry.key == _filter,
                    onTap: () => setState(() => _filter = entry.key),
                  ),
                ],
              ],
            ),
          ),
        ),
        Expanded(
          child: summaries.isEmpty
              ? EmptyView(noBots ? '还没有机器人' : '没有匹配的机器人', icon: noBots ? Icons.smart_toy_outlined : Icons.search_off)
              : ListView.builder(
                  padding: const EdgeInsets.fromLTRB(4, 2, 4, 8),
                  itemCount: summaries.length,
                  itemBuilder: (context, index) {
                    final summary = summaries[index];
                    return BotRow(
                      key: ValueKey('bot-${summary.workspace.id}'),
                      summary: summary,
                      selected: summary.workspace.id == selectedWorkspaceId,
                      onSelect: () => widget.onSelectWorkspace(summary.workspace.id),
                    );
                  },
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
