import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../client/dto.dart';
import '../../state/app_state.dart';
import '../../state/detail_panel.dart';
import '../common/guard.dart';
import '../common/widgets.dart';
import 'agents_sidebar.dart';
import 'conversation_view.dart';
import 'create_dialog.dart';
import 'detail_panel.dart';
import 'dialogs.dart';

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
        // 窄屏（<1100）挤压聊天区，自动隐藏右侧面板；宽屏按 dsh-Go 取 30% 并夹在 320–420
        final panelConversationId = panelOpen && constraints.maxWidth >= 1100 ? conversationId : null;
        final panelWidth = (constraints.maxWidth * 0.3).clamp(320.0, 420.0);
        return Row(
          children: [
            AgentsSidebar(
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
              SizedBox(width: panelWidth, child: DetailPanel(conversationId: panelConversationId)),
            ],
          ],
        );
      },
    );
  }
}
