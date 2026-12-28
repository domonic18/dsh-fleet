import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../client/dto.dart';
import '../../state/app_state.dart';
import '../../state/detail_panel.dart';
import '../common/guard.dart';
import '../common/widgets.dart';
import 'conversation_list.dart';
import 'conversation_view.dart';
import 'create_dialog.dart';
import 'detail_panel.dart';
import 'dialogs.dart';
import 'workspace_list.dart';

class AgentsPage extends ConsumerStatefulWidget {
  const AgentsPage({super.key});

  @override
  ConsumerState<AgentsPage> createState() => _AgentsPageState();
}

class _AgentsPageState extends ConsumerState<AgentsPage> {
  String? _workspaceId;
  String? _conversationId;

  Future<void> _addWorkspace() async {
    final home = ref.read(appStateProvider).value?.home ?? '/';
    final path = await showAddWorkspaceDialog(context, home);
    if (path == null || path.isEmpty) return;
    if (!mounted) return;
    await guardApi(context, () => ref.read(appStateProvider.notifier).addWorkspace(path));
  }

  Future<void> _createConversation(String? workspaceId) async {
    final appState = ref.read(appStateProvider).value;
    if (appState == null) return;
    final request = await showCreateConversationDialog(
      context,
      workspaces: appState.workspaces,
      catalog: appState.catalog,
      initialWorkspaceId: workspaceId,
    );
    if (request == null) return;
    if (!mounted) return;
    await guardApi(context, () async {
      final conversation = await ref
          .read(appStateProvider.notifier)
          .createConversation(
            workspaceId: request.workspaceId,
            agentId: request.agentId,
            model: request.model,
            permissionMode: request.permissionMode,
          );
      if (!mounted) return;
      setState(() {
        _workspaceId = conversation.workspaceId;
        _conversationId = conversation.id;
      });
    });
  }

  @override
  Widget build(BuildContext context) {
    return ref.watch(appStateProvider).when(
      loading: () => const Center(child: CircularProgressIndicator()),
      error: (error, _) => EmptyView('工作台加载失败：$error', icon: Icons.cloud_off),
      data: _buildPage,
    );
  }

  // 选中项对着当前数据校验：被删的工作区/对话自动回退，不残留悬空选中
  Widget _buildPage(AgentsState appState) {
    final workspaceId = appState.workspaces.any((item) => item.id == _workspaceId)
        ? _workspaceId
        : appState.workspaces.firstOrNull?.id;
    final conversations = appState.conversations.where((item) => item.workspaceId == workspaceId).toList();
    final conversationId = conversations.any((item) => item.id == _conversationId) ? _conversationId : null;
    final conversationCounts = <String, int>{};
    for (final conversation in appState.conversations) {
      conversationCounts[conversation.workspaceId] = (conversationCounts[conversation.workspaceId] ?? 0) + 1;
    }
    final agentLabels = {for (final item in appState.catalog) item.id: item.label};
    final panelOpen = ref.watch(detailPanelProvider.select((panel) => panel.open));
    return LayoutBuilder(
      builder: (context, constraints) {
        // 窄屏（<1100）挤压聊天区，自动隐藏右侧面板
        final panelConversationId = panelOpen && constraints.maxWidth >= 1100 ? conversationId : null;
        return Row(
          children: [
            _Sidebar(
              workspaces: appState.workspaces,
              conversationCounts: conversationCounts,
              workspaceId: workspaceId,
              conversations: conversations,
              agentLabels: agentLabels,
              conversationId: conversationId,
              onSelectWorkspace: (id) => setState(() {
                _workspaceId = id;
                _conversationId = null;
              }),
              onSelectConversation: (id) => setState(() => _conversationId = id),
              onConversationDeleted: (id) {
                if (id == _conversationId) setState(() => _conversationId = null);
              },
              onAddWorkspace: _addWorkspace,
              onCreateConversation: (id) => _createConversation(id),
            ),
            const VerticalDivider(width: 1),
            Expanded(
              child: conversationId == null
                  ? const EmptyView('选择或新建一个对话', icon: Icons.forum_outlined)
                  : ConversationView(
                      key: ValueKey(conversationId),
                      conversationId: conversationId,
                      onDeleted: () => setState(() => _conversationId = null),
                    ),
            ),
            if (panelConversationId != null) ...[
              const VerticalDivider(width: 1),
              SizedBox(width: 300, child: DetailPanel(conversationId: panelConversationId)),
            ],
          ],
        );
      },
    );
  }
}

class _Sidebar extends StatelessWidget {
  const _Sidebar({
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
    final scheme = Theme.of(context).colorScheme;
    return SizedBox(
      width: 260,
      child: Material(
        color: scheme.surfaceContainerLowest,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _SectionHeader(label: '工作区', onAdd: onAddWorkspace),
            // 工作区多时最多占一半，余下留给对话列表
            Flexible(
              child: WorkspaceList(
                workspaces: workspaces,
                conversationCounts: conversationCounts,
                selectedId: workspaceId,
                onSelect: onSelectWorkspace,
                onCreateConversation: (id) => onCreateConversation(id),
              ),
            ),
            const Divider(height: 17),
            _SectionHeader(label: '对话', onAdd: () => onCreateConversation(workspaceId)),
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
      ),
    );
  }
}

class _SectionHeader extends StatelessWidget {
  const _SectionHeader({required this.label, required this.onAdd});

  final String label;
  final VoidCallback onAdd;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 8, 4),
      child: Row(
        children: [
          Expanded(child: Text(label, style: theme.textTheme.titleSmall)),
          IconButton(tooltip: '添加', onPressed: onAdd, iconSize: 18, icon: const Icon(Icons.add)),
        ],
      ),
    );
  }
}
