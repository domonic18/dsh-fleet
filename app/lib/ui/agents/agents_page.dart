import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../client/dto.dart';
import '../../state/app_state.dart';
import '../../state/detail_panel.dart';
import '../../state/dsh_state.dart';
import '../../state/list_rules.dart';
import '../../state/prefs.dart';
import '../../state/session_selection.dart';
import '../../state/shell_nav.dart';
import '../common/guard.dart';
import '../common/widgets.dart';
import '../dsh/dsh_detail_panel.dart';
import '../dsh/session_view.dart';
import '../shell/sidebar_frame.dart';
import 'agents_sidebar.dart';
import 'conversation_view.dart';
import 'create_dialog.dart';
import 'detail_panel.dart';
import 'dialogs.dart';
import 'empty_chat.dart';

// 快照里有对话在跑时轮询目录：没打开的对话回合结束没有 SSE 可听，靠轮询收敛
const _runningSyncInterval = Duration(seconds: 3);

/// 工作台：左侧机器人分组侧栏，中间会话视图（选中态在 sessionSelectionProvider），右侧详情面板
class AgentsPage extends ConsumerStatefulWidget {
  const AgentsPage({super.key});

  @override
  ConsumerState<AgentsPage> createState() => _AgentsPageState();
}

class _AgentsPageState extends ConsumerState<AgentsPage> {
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
      ref.read(sessionSelectionProvider.notifier).selectWorkspace(workspace.id);
    });
  }

  Future<void> _createConversation(String? workspaceId, {bool dshAgent = false}) async {
    final appState = ref.read(appStateProvider).value;
    if (appState == null) return;
    final request = await showCreateConversationDialog(
      context,
      workspaces: appState.workspaces,
      initialWorkspaceId: workspaceId,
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
        ref.read(sessionSelectionProvider.notifier).selectSession(session.sessionId, workspaceId: request.workspaceId);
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
      ref.read(sessionSelectionProvider.notifier).selectConversation(conversation.id, workspaceId: conversation.workspaceId);
    });
  }

  @override
  Widget build(BuildContext context) {
    ref.listen<NewChatRequest>(newChatRequestProvider, (previous, next) {
      if (previous?.seq != next.seq) _createConversation(ref.read(effectiveSelectionProvider).workspaceId, dshAgent: next.dshAgent);
    });
    return ref.watch(appStateProvider).when(
      loading: () => const Center(child: CircularProgressIndicator()),
      error: (error, _) => EmptyView('工作台加载失败：$error', icon: Icons.cloud_off),
      data: _buildPage,
    );
  }

  Widget _buildPage(AgentsState appState) {
    _syncRunning(appState.conversations.any((item) => item.status == 'running'));
    final selection = ref.watch(effectiveSelectionProvider);
    final allSessions = ref.watch(dshSessionsProvider).value?.sessions ?? const <SessionSummary>[];
    final panelOpen = ref.watch(detailPanelProvider.select((panel) => panel.open));
    final sidebarCollapsed = ref.watch(prefsProvider.select((prefs) => prefs.sidebarCollapsed));
    final conversationId = selection.conversationId;
    final sessionId = selection.sessionId;
    // 选中的空草稿（列表天然不含）：在其机器人组内常显
    final selectedDraft = conversationId == null
        ? null
        : appState.conversations.where((item) => item.id == conversationId && isEmptyDraft(item)).firstOrNull;
    return LayoutBuilder(
      builder: (context, constraints) {
        // 窄屏自动隐藏右侧面板；宽屏按 dsh-Go 取 30% 并夹在 320–420
        final showPanel = panelOpen && constraints.maxWidth >= detailPanelMinWidth;
        final panelWidth = (constraints.maxWidth * 0.3).clamp(320.0, 420.0);
        final selectionNotifier = ref.read(sessionSelectionProvider.notifier);
        final workspace = appState.workspaces.where((item) => item.id == selection.workspaceId).firstOrNull;
        return Row(
          children: [
            if (!sidebarCollapsed) ...[
              SidePanel(
                child: AgentsSidebar(
                  workspaces: appState.workspaces,
                  conversations: appState.conversations,
                  dshSessions: allSessions,
                  pendingRequests: appState.pendingRequests,
                  selectedWorkspaceId: selection.workspaceId,
                  selectedConversationId: conversationId,
                  selectedSessionId: sessionId,
                  selectedDraft: selectedDraft,
                  agentLabels: {for (final item in appState.catalog) item.id: item.label},
                  onSelectWorkspace: selectionNotifier.selectWorkspace,
                  onSelectConversation: selectionNotifier.selectConversation,
                  onSelectSession: selectionNotifier.selectSession,
                  onCreateConversation: _createConversation,
                  onAddBot: _createBot,
                  onConversationDeleted: selectionNotifier.forgetDeleted,
                  onConversationRestored: selectionNotifier.restoreDeleted,
                ),
              ),
              const VerticalDivider(width: 1),
            ],
            Expanded(
              child: conversationId != null
                  ? ConversationView(key: ValueKey(conversationId), conversationId: conversationId)
                  : sessionId != null
                  ? DshSessionView(key: ValueKey(sessionId), sessionId: sessionId)
                  : workspace != null
                  ? EmptyChat(workspace: workspace, onCreate: () => _createConversation(workspace.id))
                  : const EmptyView('还没有机器人，点击左侧 + 创建', icon: Icons.smart_toy_outlined),
            ),
            if (showPanel && conversationId != null) ...[
              const VerticalDivider(width: 1),
              SizedBox(width: panelWidth, child: DetailPanel(conversationId: conversationId)),
            ] else if (showPanel && sessionId != null) ...[
              const VerticalDivider(width: 1),
              SizedBox(width: panelWidth, child: DshDetailPanel(sessionId: sessionId)),
            ],
          ],
        );
      },
    );
  }
}
