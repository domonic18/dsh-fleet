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
            padding: const EdgeInsets.fromLTRB(16, 4, 8, 0),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    filter == ConversationFilter.all ? '最近' : '最近 · ${conversationFilterLabels[filter]}',
                    style: theme.textTheme.bodySmall?.copyWith(fontSize: 12.5, fontWeight: FontWeight.w600, color: scheme.onSurface),
                  ),
                ),
                PopupMenuButton<ConversationFilter>(
                  tooltip: '筛选对话',
                  iconSize: 16,
                  padding: const EdgeInsets.all(6),
                  icon: Icon(
                    Icons.filter_list,
                    color: filter == ConversationFilter.all ? scheme.onSurfaceVariant : scheme.primary,
                  ),
                  onSelected: (value) => setState(() => _filter = value),
                  itemBuilder: (context) => [
                    for (final entry in conversationFilterLabels.entries)
                      CheckedPopupMenuItem(
                        value: entry.key,
                        checked: entry.key == filter,
                        child: Text(entry.value),
                      ),
                  ],
                ),
              ],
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
