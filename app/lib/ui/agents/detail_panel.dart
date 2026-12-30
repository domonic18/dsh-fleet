import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../client/dto.dart';
import '../../state/app_state.dart';
import '../../state/conversation.dart';
import '../../state/detail_data.dart';
import '../../state/detail_panel.dart';
import '../../state/timeline.dart';
import '../common/guard.dart';
import 'agent_icons.dart';
import 'agent_settings_page.dart';
import 'capsules.dart';
import 'conversation_actions.dart';
import 'detail_panel_frame.dart';
import 'detail_panel_tabs.dart';
import 'effort_picker.dart';
import 'file_tree_tab.dart';
import 'mode_picker.dart';
import 'model_picker.dart';

// 窄于这个宽度挤压聊天区，右侧详情面板自动隐藏
const double detailPanelMinWidth = 1100;

/// 页面区宽 pageWidth 下面板的停靠形态，标题栏右段与 agents_page 都按它算——两边必须同判同宽，面板的分隔线才对得上。
/// fits：放得下；docked：开着 + 放得下 + 有选中会话；width：停靠宽，取 30% 夹在 320–420
({bool fits, bool docked, double width}) detailPanelLayout(double pageWidth, {required bool open, String? conversationId, String? sessionId}) {
  final fits = pageWidth >= detailPanelMinWidth;
  return (fits: fits, docked: open && fits && (conversationId != null || sessionId != null), width: (pageWidth * 0.3).clamp(320.0, 420.0).toDouble());
}

/// 右侧「对话详情」面板：接 Riverpod 取当前对话与 Agent 目录，渲染委托给纯 widget DetailPanelBody
class DetailPanel extends ConsumerWidget {
  const DetailPanel({required this.conversationId, super.key});

  final String conversationId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(conversationProvider(conversationId));
    final conversation = state?.conversation;
    final timeline = state?.timeline;
    final appState = ref.watch(appStateProvider).value;
    final panel = ref.watch(detailPanelProvider);
    if (conversation == null || timeline == null) {
      return const Material(child: Center(child: Text('加载中…')));
    }
    final agent = appState?.catalog.where((item) => item.id == conversation.agentId).firstOrNull;
    final workspace = appState?.workspaces.where((item) => item.id == conversation.workspaceId).firstOrNull;

    // 菜单返回值三态：null = 取消，'' = 恢复默认，其余 = 值；服务端杀进程惰性重建，下条消息生效
    Future<void> pickModel(Rect anchor) async {
      if (agent == null) return;
      final selection = await showModelPicker(context, anchor: anchor, agent: agent, current: conversation.model);
      if (selection == null || selection == (conversation.model ?? '') || !context.mounted) return;
      await guardApi(context, () => ref.read(appStateProvider.notifier).configureConversation(conversation.id, model: selection));
    }

    Future<void> pickMode(Rect anchor) async {
      if (agent == null) return;
      final selection = await showModePicker(context, anchor: anchor, agent: agent, current: conversation.permissionMode);
      if (selection == null || selection == (conversation.permissionMode ?? '') || !context.mounted) return;
      await guardApi(
        context,
        () => ref.read(appStateProvider.notifier).configureConversation(conversation.id, permissionMode: selection),
      );
    }

    Future<void> pickEffort(Rect anchor) async {
      if (agent == null) return;
      final selection = await showEffortPicker(
        context,
        anchor: anchor,
        agent: agent,
        current: conversation.effort,
        subtitle: effectiveModel(conversation, agent),
      );
      if (selection == null || selection == (conversation.effort ?? '') || !context.mounted) return;
      await guardApi(
        context,
        () => ref.read(appStateProvider.notifier).configureConversation(conversation.id, effort: selection),
      );
    }

    return DetailPanelBody(
      conversation: conversation,
      agent: agent,
      workspaceName: workspace?.name,
      workspacePath: workspace?.path,
      entries: timeline.entries,
      conversationRunning: conversation.status == 'running',
      tab: panel.tab,
      onTab: (tab) => ref.read(detailPanelProvider.notifier).selectTab(tab),
      onRename: () => renameConversationFlow(context, ref, conversation),
      // ACP 驱动不消费 model；无权限模式的 Agent 不显示该行
      onPickModel: agent == null || conversation.kind == acpKind ? null : pickModel,
      onPickMode: agent == null || agent.permissionModes.isEmpty ? null : pickMode,
      onPickEffort: agent == null || conversation.kind == acpKind || agent.efforts.isEmpty ? null : pickEffort,
      onOpenAgentSettings: (_) => Navigator.of(context).push(AgentSettingsPage.route(conversation.agentId)),
    );
  }
}

class DetailPanelBody extends StatelessWidget {
  const DetailPanelBody({
    required this.conversation,
    required this.agent,
    required this.workspaceName,
    this.workspacePath,
    required this.entries,
    required this.conversationRunning,
    required this.tab,
    required this.onTab,
    required this.onRename,
    this.onPickModel,
    this.onPickMode,
    this.onPickEffort,
    this.onOpenAgentSettings,
    super.key,
  });

  final ConversationRecord conversation;
  final CatalogItem? agent;
  final String? workspaceName;
  // 工作目录：有才给文件树 tab
  final String? workspacePath;
  final List<TimelineEntry> entries;
  final bool conversationRunning;
  final String tab;
  final ValueChanged<String> onTab;
  final VoidCallback onRename;
  final void Function(Rect anchor)? onPickModel;
  final void Function(Rect anchor)? onPickMode;
  final void Function(Rect anchor)? onPickEffort;
  final void Function(Rect anchor)? onOpenAgentSettings;

  @override
  Widget build(BuildContext context) {
    final data = DetailData.from(entries, conversationRunning: conversationRunning);
    final workspacePath = this.workspacePath;
    final (:tabs, :active) = buildDetailTabs(data, tab, files: workspacePath != null);
    return DetailPanelFrame(
      icon: AgentIcon(agentId: conversation.agentId, kind: conversation.kind, size: 20, running: conversationRunning),
      agentLabel: agent?.label ?? conversation.agentId,
      renameTooltip: '重命名对话',
      onRename: onRename,
      tabs: tabs,
      activeTab: active,
      onTab: onTab,
      child: switch (active) {
        detailTabDiff => DiffTab(diffs: data.diffs),
        detailTabFiles => FileTreeTab(
          rootPath: workspacePath!,
          diffs: data.diffs,
          toolRevision: data.finishedTools,
          running: conversationRunning,
        ),
        detailTabUsage => UsageTab(groups: data.groups, total: data.totalUsage!, totalSteps: data.totalSteps),
        detailTabTodo => TodoTab(todos: data.latestTodo!),
        _ => InfoTab(
          conversation: conversation,
          agent: agent,
          workspaceName: workspaceName,
          data: data,
          onPickModel: onPickModel,
          onPickMode: onPickMode,
          onPickEffort: onPickEffort,
          onOpenAgentSettings: onOpenAgentSettings,
          // 运行中服务端拒绝改配置（409），行保持显示但不可点
          actionsEnabled: !conversationRunning,
        ),
      },
    );
  }
}
