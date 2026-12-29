import 'package:material_ui/material_ui.dart';

import '../../client/dto.dart';
import '../shell/sidebar_frame.dart';
import 'conversation_list.dart';
import 'list_groups.dart';
import 'workspace_section.dart';

/// 对话页侧栏：常驻工作区区 + 「最近」列表（外部对话 + 原生会话），头部带状态筛选
class AgentsSidebar extends StatefulWidget {
  const AgentsSidebar({
    required this.workspaces,
    required this.conversationCounts,
    required this.workspaceId,
    required this.conversations,
    required this.agentLabels,
    required this.conversationId,
    required this.workspacePaths,
    required this.home,
    required this.nativeSessions,
    required this.selectedSessionId,
    required this.onSelectWorkspace,
    required this.onSelectConversation,
    required this.onSelectSession,
    required this.onConversationDeleted,
    this.onConversationRestored,
    required this.onAddWorkspace,
    required this.onCreateConversation,
    this.pendingRequests = const {},
    super.key,
  });

  final List<WorkspaceRecord> workspaces;
  final Map<String, int> conversationCounts;
  final String? workspaceId;
  final List<ConversationRecord> conversations;
  final Map<String, String> agentLabels;
  final String? conversationId;
  final Map<String, String> workspacePaths;
  final String home;
  final List<SessionSummary> nativeSessions;
  final String? selectedSessionId;
  final void Function(String? id) onSelectWorkspace;
  final void Function(String id) onSelectConversation;
  final void Function(String sessionId) onSelectSession;
  final void Function(String id) onConversationDeleted;
  final void Function(String id)? onConversationRestored;
  final VoidCallback onAddWorkspace;
  final void Function(String? workspaceId) onCreateConversation;
  final Map<String, int> pendingRequests;

  @override
  State<AgentsSidebar> createState() => _AgentsSidebarState();
}

class _AgentsSidebarState extends State<AgentsSidebar> {
  ConversationFilter _filter = ConversationFilter.all;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final filter = _filter;
    return WorkbenchSidebar(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          WorkspaceSection(
            workspaces: widget.workspaces,
            conversationCounts: widget.conversationCounts,
            selectedId: widget.workspaceId,
            onSelect: widget.onSelectWorkspace,
            onCreateConversation: widget.onCreateConversation,
            onAddWorkspace: widget.onAddWorkspace,
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(10, 12, 10, 6),
            child: Text(
              '最近',
              style: theme.textTheme.labelSmall?.copyWith(
                fontSize: 12,
                fontWeight: FontWeight.w600,
                letterSpacing: 0.8,
                color: scheme.onSurfaceVariant,
              ),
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
            child: ConversationList(
              conversations: widget.conversations,
              selectedId: widget.conversationId,
              onSelect: widget.onSelectConversation,
              onDeleted: widget.onConversationDeleted,
              onRestored: widget.onConversationRestored,
              agentLabel: (agentId) => widget.agentLabels[agentId],
              workspacePaths: widget.workspacePaths,
              home: widget.home,
              nativeSessions: widget.nativeSessions,
              selectedNativeId: widget.selectedSessionId,
              onSelectNative: widget.onSelectSession,
              filter: filter,
              pendingRequests: widget.pendingRequests,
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
