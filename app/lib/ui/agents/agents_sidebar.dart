import 'package:material_ui/material_ui.dart';

import '../../client/dto.dart';
import '../shell/sidebar_frame.dart';
import 'conversation_list.dart';
import 'workspace_section.dart';

/// 对话页侧栏：常驻工作区区 + 「最近」列表（外部对话 + 原生会话）
class AgentsSidebar extends StatelessWidget {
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

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return WorkbenchSidebar(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          WorkspaceSection(
            workspaces: workspaces,
            conversationCounts: conversationCounts,
            selectedId: workspaceId,
            onSelect: onSelectWorkspace,
            onCreateConversation: onCreateConversation,
            onAddWorkspace: onAddWorkspace,
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 2),
            child: Text(
              '最近',
              style: theme.textTheme.bodySmall?.copyWith(fontSize: 12.5, fontWeight: FontWeight.w600, color: scheme.onSurface),
            ),
          ),
          Expanded(
            child: ConversationList(
              conversations: conversations,
              selectedId: conversationId,
              onSelect: onSelectConversation,
              onDeleted: onConversationDeleted,
              onRestored: onConversationRestored,
              agentLabel: (agentId) => agentLabels[agentId],
              workspacePaths: workspacePaths,
              home: home,
              nativeSessions: nativeSessions,
              selectedNativeId: selectedSessionId,
              onSelectNative: onSelectSession,
            ),
          ),
        ],
      ),
    );
  }
}
