import 'package:material_ui/material_ui.dart';

import '../../client/dto.dart';
import '../shell/sidebar_frame.dart';
import 'conversation_list.dart';
import 'workspace_sheet.dart';

/// 外部 Agent 页侧栏：工作区切换行 + 「最近」对话列表
class AgentsSidebar extends StatelessWidget {
  const AgentsSidebar({
    required this.workspaces,
    required this.conversationCounts,
    required this.workspaceId,
    required this.conversations,
    required this.agentLabels,
    required this.conversationId,
    required this.onSelectWorkspace,
    required this.onSelectConversation,
    required this.onConversationDeleted,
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
  final void Function(String id) onSelectWorkspace;
  final void Function(String id) onSelectConversation;
  final void Function(String id) onConversationDeleted;
  final VoidCallback onAddWorkspace;
  final void Function(String? workspaceId) onCreateConversation;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final current = workspaces.where((workspace) => workspace.id == workspaceId).firstOrNull;
    return WorkbenchSidebar(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _WorkspaceSwitcher(
            current: current,
            onTap: () => showWorkspaceSheet(
              context,
              workspaces: workspaces,
              conversationCounts: conversationCounts,
              selectedId: workspaceId,
              onSelect: onSelectWorkspace,
              onCreateConversation: onCreateConversation,
              onAddWorkspace: onAddWorkspace,
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 10, 8, 0),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    '最近',
                    style: theme.textTheme.bodySmall?.copyWith(fontSize: 12.5, fontWeight: FontWeight.w600, color: scheme.onSurface),
                  ),
                ),
                SidebarIconButton(icon: Icons.edit_square, tooltip: '新建对话', onPressed: () => onCreateConversation(workspaceId)),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 2, 16, 2),
            child: Text(
              current == null ? '暂无工作区' : '${current.name} 的对话',
              style: theme.textTheme.labelSmall?.copyWith(color: scheme.onSurfaceVariant),
              overflow: TextOverflow.ellipsis,
            ),
          ),
          Expanded(
            child: ConversationList(
              conversations: conversations,
              selectedId: conversationId,
              onSelect: onSelectConversation,
              onDeleted: onConversationDeleted,
              agentLabel: (agentId) => agentLabels[agentId],
            ),
          ),
        ],
      ),
    );
  }
}

class _WorkspaceSwitcher extends StatelessWidget {
  const _WorkspaceSwitcher({required this.current, required this.onTap});

  final WorkspaceRecord? current;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.fromLTRB(10, 4, 10, 2),
      child: Material(
        color: scheme.surface.withValues(alpha: 0),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8), side: BorderSide(color: scheme.outlineVariant)),
        child: InkWell(
          borderRadius: BorderRadius.circular(8),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
            child: Row(
              children: [
                Icon(current?.pinned == true ? Icons.push_pin_outlined : Icons.folder_outlined, size: 16, color: scheme.onSurfaceVariant),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    current?.name ?? '选择工作区',
                    style: TextStyle(fontSize: 13, color: scheme.onSurface),
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                Icon(Icons.expand_more_rounded, size: 16, color: scheme.onSurfaceVariant),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
