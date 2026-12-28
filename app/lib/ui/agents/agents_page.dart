import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../client/dto.dart';
import '../../state/app_state.dart';
import '../../state/detail_panel.dart';
import '../../state/dsh_state.dart';
import '../../state/shell_nav.dart';
import '../common/guard.dart';
import '../common/widgets.dart';
import '../dsh/session_view.dart';
import 'agents_sidebar.dart';
import 'conversation_view.dart';
import 'create_dialog.dart';
import 'detail_panel.dart';
import 'dialogs.dart';

// 快照里有对话在跑时轮询目录：没打开的对话回合结束没有 SSE 可听，靠轮询收敛
const _runningSyncInterval = Duration(seconds: 3);

class AgentsPage extends ConsumerStatefulWidget {
  const AgentsPage({super.key});

  @override
  ConsumerState<AgentsPage> createState() => _AgentsPageState();
}

class _AgentsPageState extends ConsumerState<AgentsPage> {
  // _workspaceId 为 null = 全部对话
  String? _workspaceId;
  String? _conversationId;
  String? _sessionId;
  Timer? _runningSync;

  @override
  void dispose() {
    _runningSync?.cancel();
    super.dispose();
  }

  void _syncRunning(bool anyRunning) {
    if (anyRunning && _runningSync == null) {
      _runningSync = Timer.periodic(_runningSyncInterval, (_) => ref.read(appStateProvider.notifier).sync());
    } else if (!anyRunning && _runningSync != null) {
      _runningSync!.cancel();
      _runningSync = null;
    }
  }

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
      if (request.nativeDsh) {
        final workspace = appState.workspaces.where((item) => item.id == request.workspaceId).firstOrNull;
        final notifier = ref.read(dshSessionsProvider.notifier);
        final session = await notifier.createSession(cwd: workspace?.path);
        final model = request.dshModel;
        if (model != null) await notifier.selectModel(session.sessionId, model);
        if (!mounted) return;
        setState(() {
          _workspaceId = request.workspaceId;
          _conversationId = null;
          _sessionId = session.sessionId;
        });
        return;
      }
      final conversation = await ref
          .read(appStateProvider.notifier)
          .createConversation(
            workspaceId: request.workspaceId,
            agentId: request.agentId!,
            model: request.model,
            permissionMode: request.permissionMode,
          );
      if (!mounted) return;
      setState(() {
        _workspaceId = conversation.workspaceId;
        _conversationId = conversation.id;
        _sessionId = null;
      });
    });
  }

  bool _samePath(String? a, String b) {
    if (a == null) return false;
    String strip(String value) => value.length > 1 && value.endsWith('/') ? value.substring(0, value.length - 1) : value;
    return strip(a) == strip(b);
  }

  @override
  Widget build(BuildContext context) {
    ref.listen<int>(newChatRequestProvider, (previous, next) {
      if (previous != next) _createConversation(_workspaceId);
    });
    return ref.watch(appStateProvider).when(
      loading: () => const Center(child: CircularProgressIndicator()),
      error: (error, _) => EmptyView('工作台加载失败：$error', icon: Icons.cloud_off),
      data: _buildPage,
    );
  }

  // 选中项对着当前数据校验：被删的工作区/对话/会话自动回退，不残留悬空选中
  Widget _buildPage(AgentsState appState) {
    _syncRunning(appState.conversations.any((item) => item.status == 'running'));
    final workspaceId = appState.workspaces.any((item) => item.id == _workspaceId) ? _workspaceId : null;
    final workspace = appState.workspaces.where((item) => item.id == workspaceId).firstOrNull;
    final conversations = workspaceId == null
        ? appState.conversations
        : appState.conversations.where((item) => item.workspaceId == workspaceId).toList();
    final conversationId = conversations.any((item) => item.id == _conversationId) ? _conversationId : null;
    final allSessions = ref.watch(dshSessionsProvider).value?.sessions ?? const <SessionSummary>[];
    final sessions = workspace == null
        ? allSessions
        : allSessions.where((session) => _samePath(session.cwd, workspace.path)).toList();
    final sessionId = sessions.any((item) => item.sessionId == _sessionId) ? _sessionId : null;
    final conversationCounts = <String, int>{};
    for (final conversation in appState.conversations) {
      conversationCounts[conversation.workspaceId] = (conversationCounts[conversation.workspaceId] ?? 0) + 1;
    }
    final agentLabels = {for (final item in appState.catalog) item.id: item.label};
    final workspacePaths = {for (final item in appState.workspaces) item.id: item.path};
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
              workspacePaths: workspacePaths,
              home: appState.home,
              nativeSessions: sessions,
              selectedSessionId: sessionId,
              onSelectWorkspace: (id) => setState(() {
                _workspaceId = id;
                _conversationId = null;
                _sessionId = null;
              }),
              onSelectConversation: (id) => setState(() {
                _conversationId = id;
                _sessionId = null;
              }),
              onSelectSession: (id) => setState(() {
                _sessionId = id;
                _conversationId = null;
              }),
              onConversationDeleted: (id) {
                if (id == _conversationId) setState(() => _conversationId = null);
              },
              onAddWorkspace: _addWorkspace,
              onCreateConversation: _createConversation,
            ),
            const VerticalDivider(width: 1),
            Expanded(
              child: conversationId != null
                  ? ConversationView(
                      key: ValueKey(conversationId),
                      conversationId: conversationId,
                      onDeleted: () => setState(() => _conversationId = null),
                    )
                  : sessionId != null
                  ? DshSessionView(key: ValueKey(sessionId), sessionId: sessionId)
                  : const EmptyView('选择或新建一个对话', icon: Icons.forum_outlined),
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
