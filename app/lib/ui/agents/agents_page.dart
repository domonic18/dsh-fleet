import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../client/dto.dart';
import '../../state/app_state.dart';
import '../../state/conversation.dart';
import '../../state/detail_panel.dart';
import '../../state/dsh_state.dart';
import '../../state/prefs.dart';
import '../../state/shell_nav.dart';
import '../common/guard.dart';
import '../common/widgets.dart';
import '../dsh/dsh_detail_panel.dart';
import '../dsh/session_view.dart';
import '../shell/sidebar_frame.dart';
import 'agents_sidebar.dart';
import 'conversation_panel.dart';
import 'conversation_view.dart';
import 'create_dialog.dart';
import 'detail_panel.dart';
import 'dialogs.dart';
import 'empty_chat.dart';
import 'list_groups.dart';

// 快照里有对话在跑时轮询目录：没打开的对话回合结束没有 SSE 可听，靠轮询收敛
const _runningSyncInterval = Duration(seconds: 3);

class AgentsPage extends ConsumerStatefulWidget {
  const AgentsPage({super.key});

  @override
  ConsumerState<AgentsPage> createState() => _AgentsPageState();
}

class _AgentsPageState extends ConsumerState<AgentsPage> {
  String? _workspaceId;
  String? _conversationId;
  String? _sessionId;
  // 删除时正打开的对话：撤销删除后重新打开；期间切走别处就作废
  String? _reopenOnRestore;
  // 中间对话区的对话列表面板开合（头部「对话列表」图标切换）
  bool _conversationsOpen = false;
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

  // 切换选中（机器人/对话/DSH 会话/新建）的公共收尾：丢掉空草稿、作废撤销重开，再应用变更
  void _switchSelection(VoidCallback update) {
    _discardEmptyDraft();
    setState(() {
      _reopenOnRestore = null;
      update();
    });
  }

  void _forgetDeleted(String id) {
    if (id != _conversationId) return;
    setState(() {
      _reopenOnRestore = id;
      _conversationId = null;
    });
  }

  void _restoreDeleted(String id) {
    if (!mounted || _reopenOnRestore != id) return;
    setState(() {
      _reopenOnRestore = null;
      _conversationId = id;
    });
  }

  // 切走时丢掉没发过消息的空草稿（软删，可撤销）。目录快照可能落后于发送：
  // 本地 SSE 已有回合在跑或已有条目就不删，避免把刚发出的消息连对话一起删掉
  void _discardEmptyDraft() {
    final id = _conversationId;
    if (id == null) return;
    final draft = ref.read(appStateProvider).value?.conversations.where((item) => item.id == id).firstOrNull;
    if (draft == null || !isEmptyDraft(draft)) return;
    final live = ref.read(conversationProvider(id));
    if (live?.conversation?.status == 'running' || (live?.timeline?.entries.isNotEmpty ?? false)) return;
    unawaited(_discard(id));
  }

  Future<void> _discard(String id) async {
    try {
      await ref.read(appStateProvider.notifier).deleteConversation(id);
    } catch (_) {
      /* 删不掉就留着：服务端一天后自动清理 */
    }
  }

  String? _currentWorkspaceId() {
    final state = ref.read(appStateProvider).value;
    if (state == null) return null;
    if (state.workspaces.any((item) => item.id == _workspaceId)) return _workspaceId;
    return state.workspaces.firstOrNull?.id;
  }

  Future<void> _createBot() async {
    final appState = ref.read(appStateProvider).value;
    final home = appState?.home ?? '/';
    final request = await showCreateBotDialog(
      context,
      home,
      recentPaths: [for (final workspace in appState?.workspaces ?? const <WorkspaceRecord>[]) workspace.path],
    );
    if (request == null || request.path.isEmpty) return;
    if (!mounted) return;
    await guardApi(context, () async {
      final workspace = await ref.read(appStateProvider.notifier).addWorkspace(
        request.path,
        name: request.name,
        avatarIcon: request.avatarIcon,
        avatarColor: request.avatarColor,
      );
      if (!mounted) return;
      _switchSelection(() {
        _workspaceId = workspace.id;
        _conversationId = null;
        _sessionId = null;
      });
    });
  }

  Future<void> _createConversation(String? workspaceId, {bool dshAgent = false}) async {
    final appState = ref.read(appStateProvider).value;
    if (appState == null) return;
    final request = await showCreateConversationDialog(
      context,
      workspaces: appState.workspaces,
      initialWorkspaceId: workspaceId ?? _currentWorkspaceId(),
      initialDshAgent: dshAgent,
    );
    if (request == null) return;
    if (!mounted) return;
    await guardApi(context, () async {
      if (request.isDsh) {
        final workspace = appState.workspaces.where((item) => item.id == request.workspaceId).firstOrNull;
        final notifier = ref.read(dshSessionsProvider.notifier);
        final session = await notifier.createSession(cwd: workspace?.path);
        final model = request.dshModel;
        if (model != null) await notifier.selectModel(session.sessionId, model);
        if (!mounted) return;
        _switchSelection(() {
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
            effort: request.effort,
          );
      if (!mounted) return;
      _switchSelection(() {
        _workspaceId = conversation.workspaceId;
        _conversationId = conversation.id;
        _sessionId = null;
      });
    });
  }

  void _toggleConversations() => setState(() => _conversationsOpen = !_conversationsOpen);

  @override
  Widget build(BuildContext context) {
    ref.listen<NewChatRequest>(newChatRequestProvider, (previous, next) {
      if (previous?.seq != next.seq) _createConversation(_currentWorkspaceId(), dshAgent: next.dshAgent);
    });
    return ref.watch(appStateProvider).when(
      loading: () => const Center(child: CircularProgressIndicator()),
      error: (error, _) => EmptyView('工作台加载失败：$error', icon: Icons.cloud_off),
      data: _buildPage,
    );
  }

  // 选中项对着当前数据校验：机器人回退首个，会话缺省回落最近对话/首个 DSH 会话
  Widget _buildPage(AgentsState appState) {
    _syncRunning(appState.conversations.any((item) => item.status == 'running'));
    final workspaceId = appState.workspaces.any((item) => item.id == _workspaceId)
        ? _workspaceId
        : appState.workspaces.firstOrNull?.id;
    final workspace = appState.workspaces.where((item) => item.id == workspaceId).firstOrNull;
    // 空草稿只显示当前选中的那个（切走即删；关页/崩溃残留的服务端一天后清）
    final visible = appState.conversations.where((item) => !isEmptyDraft(item) || item.id == _conversationId).toList();
    final botConversations = workspace == null
        ? const <ConversationRecord>[]
        : (visible.where((item) => item.workspaceId == workspace.id).toList()
            ..sort((a, b) => b.updatedAt.compareTo(a.updatedAt)));
    final allSessions = ref.watch(dshSessionsProvider).value?.sessions ?? const <SessionSummary>[];
    final botSessions = workspace == null
        ? const <SessionSummary>[]
        : allSessions.where((session) => sameDirPath(session.cwd, workspace.path)).toList();
    final String? conversationId;
    final String? sessionId;
    if (_conversationId != null && botConversations.any((item) => item.id == _conversationId)) {
      conversationId = _conversationId;
      sessionId = null;
    } else if (_sessionId != null && botSessions.any((item) => item.sessionId == _sessionId)) {
      conversationId = null;
      sessionId = _sessionId;
    } else {
      // 选中机器人时默认显示最近对话；没有对话回落该机器人的第一个 DSH 会话
      final latest = botConversations.firstOrNull;
      conversationId = latest?.id;
      sessionId = latest == null ? botSessions.firstOrNull?.sessionId : null;
    }
    final agentLabels = {for (final item in appState.catalog) item.id: item.label};
    final workspacePaths = {for (final item in appState.workspaces) item.id: item.path};
    final panelOpen = ref.watch(detailPanelProvider.select((panel) => panel.open));
    final sidebarCollapsed = ref.watch(prefsProvider.select((prefs) => prefs.sidebarCollapsed));
    return LayoutBuilder(
      builder: (context, constraints) {
        // 窄屏（<1100）挤压聊天区，自动隐藏右侧面板；宽屏按 dsh-Go 取 30% 并夹在 320–420
        final showPanel = panelOpen && constraints.maxWidth >= 1100;
        final panelConversationId = showPanel ? conversationId : null;
        final panelSessionId = showPanel ? sessionId : null;
        final panelWidth = (constraints.maxWidth * 0.3).clamp(320.0, 420.0);
        return Row(
          children: [
            if (!sidebarCollapsed) ...[
              AgentsSidebar(
                workspaces: appState.workspaces,
                conversations: appState.conversations,
                dshSessions: allSessions,
                selectedWorkspaceId: workspaceId,
                onSelectWorkspace: (id) {
                  if (id == workspaceId) return;
                  _switchSelection(() {
                    _workspaceId = id;
                    _conversationId = null;
                    _sessionId = null;
                  });
                },
                onAddBot: _createBot,
                pendingRequests: appState.pendingRequests,
              ),
              const VerticalDivider(width: 1),
            ],
            if (_conversationsOpen && workspace != null) ...[
              ConversationPanel(
                workspace: workspace,
                conversations: botConversations,
                dshSessions: botSessions,
                selectedConversationId: conversationId,
                selectedSessionId: sessionId,
                agentLabels: agentLabels,
                workspacePaths: workspacePaths,
                home: appState.home,
                onSelectConversation: (id) {
                  if (id == conversationId) return;
                  _switchSelection(() {
                    _conversationId = id;
                    _sessionId = null;
                  });
                },
                onSelectSession: (id) {
                  if (id == sessionId) return;
                  _switchSelection(() {
                    _sessionId = id;
                    _conversationId = null;
                  });
                },
                onConversationDeleted: _forgetDeleted,
                onConversationRestored: _restoreDeleted,
                onCreateConversation: _createConversation,
                onClose: () => setState(() => _conversationsOpen = false),
              ),
              const VerticalDivider(width: 1),
            ],
            Expanded(
              child: conversationId != null
                  ? ConversationView(
                      key: ValueKey(conversationId),
                      conversationId: conversationId,
                      onDeleted: () => _forgetDeleted(conversationId!),
                      onRestored: () => _restoreDeleted(conversationId!),
                      onToggleConversations: _toggleConversations,
                    )
                  : sessionId != null
                  ? DshSessionView(key: ValueKey(sessionId), sessionId: sessionId, onToggleConversations: _toggleConversations)
                  : CollapsedSidebarHost(
                      child: workspace != null
                          ? EmptyChat(workspace: workspace, onCreate: () => _createConversation(workspace.id))
                          : const EmptyView('还没有机器人，点击右上角 + 创建', icon: Icons.smart_toy_outlined),
                    ),
            ),
            if (panelConversationId != null) ...[
              const VerticalDivider(width: 1),
              SizedBox(width: panelWidth, child: DetailPanel(conversationId: panelConversationId)),
            ] else if (panelSessionId != null) ...[
              const VerticalDivider(width: 1),
              SizedBox(width: panelWidth, child: DshDetailPanel(sessionId: panelSessionId)),
            ],
          ],
        );
      },
    );
  }
}
