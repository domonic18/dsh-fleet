import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../client/dto.dart';
import '../../../state/app_state.dart';
import '../../../state/conversation.dart';
import '../../../state/detail_data.dart';
import '../../../state/detail_panel.dart';
import '../../../state/timeline.dart';
import '../agent_icons.dart';
import '../settings/agent_settings_page.dart';
import '../conversation_actions.dart';
import '../conversation_config.dart';
import 'detail_info_tab.dart';
import 'detail_panel_frame.dart';
import 'detail_panel_tabs.dart';
import '../files/file_tree_tab.dart';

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
    final agent = appState?.catalog.byId(conversation.agentId);
    final workspace = appState?.workspaces.byId(conversation.workspaceId);

    return DetailPanelBody(
      conversation: conversation,
      agent: agent,
      workspaceName: workspace?.name,
      deviceName: workspace?.deviceName,
      workspacePath: workspace?.path,
      entries: timeline.entries,
      conversationRunning: conversation.status == ConversationStatus.running,
      tab: panel.tab,
      onTab: (tab) => ref.read(detailPanelProvider.notifier).selectTab(tab),
      onRename: () => renameConversationFlow(context, ref, conversation),
      // ACP 驱动不消费 model；无权限模式的 Agent 不显示该行
      onPickModel: agent == null || conversation.kind == acpKind
          ? null
          : (anchor) => pickConversationModel(context, ref, conversation, agent, anchor),
      onPickMode: agent == null || agent.permissionModes.isEmpty
          ? null
          : (anchor) => pickConversationMode(context, ref, conversation, agent, anchor),
      onPickEffort: agent == null || conversation.kind == acpKind || agent.efforts.isEmpty
          ? null
          : (anchor) => pickConversationEffort(context, ref, conversation, agent, anchor),
      onOpenAgentSettings: (_) => Navigator.of(context).push(AgentSettingsPage.route(conversation.agentId)),
    );
  }
}

class DetailPanelBody extends StatelessWidget {
  const DetailPanelBody({
    required this.conversation,
    required this.agent,
    required this.workspaceName,
    this.deviceName,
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
  final String? deviceName;
  // 工作目录：有才给文件树 tab
  final String? workspacePath;
  final List<TimelineEntry> entries;
  final bool conversationRunning;
  final DetailTab tab;
  final ValueChanged<DetailTab> onTab;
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
        DetailTab.diff => DiffTab(diffs: data.diffs),
        DetailTab.files => FileTreeTab(
          rootPath: workspacePath!,
          diffs: data.diffs,
          finishedTools: data.finishedTools,
          running: conversationRunning,
        ),
        DetailTab.usage => UsageTab(groups: data.groups, total: data.totalUsage!, totalSteps: data.totalSteps),
        DetailTab.todo => TodoTab(todos: data.latestTodo!),
        _ => InfoTab(
          conversation: conversation,
          agent: agent,
          workspaceName: workspaceName,
          deviceName: deviceName,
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
