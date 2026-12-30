import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../client/dto.dart';
import '../../state/app_state.dart';
import '../../state/detail_panel.dart';
import '../../state/dsh_state.dart';
import '../../state/file_preview.dart';
import '../../state/list_rules.dart';
import '../../state/prefs.dart';
import '../../state/session_selection.dart';
import '../../state/shell_nav.dart';
import '../common/guard.dart';
import '../common/widgets.dart';
import '../dsh/dsh_detail_panel.dart';
import '../shell/columns.dart';
import '../dsh/session_view.dart';
import '../shell/sidebar_frame.dart';
import 'agents_sidebar.dart';
import 'conversation_view.dart';
import 'create_dialog.dart';
import 'detail_panel.dart';
import 'dialogs.dart';
import 'empty_chat.dart';
import 'file_preview_pane.dart';

/// 工作台：左侧机器人分组侧栏，中间会话视图（选中态在 sessionSelectionProvider），
/// 打开文件时在它与右侧详情面板之间多一列文件预览；各列宽度由 shellColumnsLayout 统一算（标题栏同口径）
class AgentsPage extends ConsumerStatefulWidget {
  const AgentsPage({super.key});

  @override
  ConsumerState<AgentsPage> createState() => _AgentsPageState();
}

class _AgentsPageState extends ConsumerState<AgentsPage> {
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
      switch (request.target) {
        case DshTarget():
          final workspace = appState.workspaces.where((item) => item.id == request.workspaceId).firstOrNull;
          final notifier = ref.read(dshSessionsProvider.notifier);
          final session = await notifier.createSession(cwd: workspace?.path);
          final model = request.dshModel;
          if (model != null) await notifier.selectModel(session.sessionId, model);
          if (!mounted) return;
          ref.read(sessionSelectionProvider.notifier).selectSession(session.sessionId, workspaceId: request.workspaceId);
        case AgentTarget(:final agentId):
          final conversation = await ref
              .read(appStateProvider.notifier)
              .createConversation(
                workspaceId: request.workspaceId,
                agentId: agentId,
                model: request.model,
                permissionMode: request.permissionMode,
                effort: request.effort,
              );
          if (!mounted) return;
          ref.read(sessionSelectionProvider.notifier).selectConversation(conversation.id, workspaceId: conversation.workspaceId);
      }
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
    final selection = ref.watch(effectiveSelectionProvider);
    final allSessions = ref.watch(dshSessionsProvider).value?.sessions ?? const <SessionSummary>[];
    final panelOpen = ref.watch(detailPanelProvider.select((panel) => panel.open));
    final sidebarCollapsed = ref.watch(prefsProvider.select((prefs) => prefs.sidebarCollapsed));
    final conversationCollapsed = ref.watch(prefsProvider.select((prefs) => prefs.conversationColumnCollapsed));
    final previewOpen = ref.watch(activeFilePreviewProvider) != null;
    // 选中的空草稿（列表天然不含）：在其机器人组内常显
    final selectedDraft = switch (selection) {
      ConversationSelection(:final conversationId) =>
        appState.conversations.where((item) => item.id == conversationId && isEmptyDraft(item)).firstOrNull,
      _ => null,
    };
    return LayoutBuilder(
      builder: (context, constraints) {
        final columns = shellColumnsLayout(
          constraints.maxWidth,
          sidebarCollapsed: sidebarCollapsed,
          conversationColumnCollapsed: conversationCollapsed,
          panelOpen: panelOpen,
          previewOpen: previewOpen,
          hasSession: selection.isSession,
        );
        final selectionNotifier = ref.read(sessionSelectionProvider.notifier);
        final workspace = appState.workspaces.where((item) => item.id == selection.workspaceId).firstOrNull;
        final Widget session = switch (selection) {
          ConversationSelection(:final conversationId) => ConversationView(key: ValueKey(conversationId), conversationId: conversationId),
          DshSessionSelection(:final sessionId) => DshSessionView(key: ValueKey(sessionId), sessionId: sessionId),
          BotSelection() when workspace != null => EmptyChat(workspace: workspace, onCreate: () => _createConversation(workspace.id)),
          // 选中的机器人已不在快照里（刚被移除）：与还没有机器人同态
          BotSelection() || NoSelection() => const EmptyView('还没有机器人，点击左侧 + 创建', icon: Icons.smart_toy_outlined),
        };
        // 窗口太窄放不下两列时预览盖住对话列：对话保持挂载，输入框草稿与滚动位置不丢
        final conversationShown = columns.previewWidth == 0 || columns.conversationWidth > 0;
        return Row(
          children: [
            if (!sidebarCollapsed) ...[
              AgentsSidebar(
                conversationCollapsed: conversationCollapsed,
                onToggleConversationColumn: ref.read(prefsProvider.notifier).toggleConversationColumnCollapsed,
                workspaces: appState.workspaces,
                conversations: appState.conversations,
                dshSessions: allSessions,
                pendingRequests: appState.pendingRequests,
                selectedWorkspaceId: selection.workspaceId,
                selectedConversationId: switch (selection) {
                  ConversationSelection(:final conversationId) => conversationId,
                  _ => null,
                },
                selectedSessionId: switch (selection) {
                  DshSessionSelection(:final sessionId) => sessionId,
                  _ => null,
                },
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
              const VerticalDivider(width: shellDividerWidth),
            ],
            // 对话列吃掉余量（与算出的宽度一致）；预览列与面板按算好的宽，标题栏同口径
            if (conversationShown) Expanded(child: session),
            if (columns.previewWidth > 0) ...[
              if (conversationShown) const VerticalDivider(width: shellDividerWidth),
              SizedBox(
                width: columns.previewWidth,
                child: conversationShown ? const FilePreviewPane() : Stack(children: [Positioned.fill(child: session), const Positioned.fill(child: FilePreviewPane())]),
              ),
            ],
            if (columns.panelDocked) ...[
              const VerticalDivider(width: shellDividerWidth),
              SizedBox(
                width: columns.panelWidth,
                child: switch (selection) {
                  ConversationSelection(:final conversationId) => DetailPanel(conversationId: conversationId),
                  DshSessionSelection(:final sessionId) => DshDetailPanel(sessionId: sessionId),
                  // 面板只在选中会话时停靠，走不到这里
                  NoSelection() || BotSelection() => const SizedBox.shrink(),
                },
              ),
            ],
          ],
        );
      },
    );
  }
}
