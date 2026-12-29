import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../client/dto.dart';
import '../../state/app_state.dart';
import '../../state/conversation.dart';
import '../../state/detail_data.dart';
import '../../state/detail_panel.dart';
import '../../state/shell_nav.dart';
import '../../state/timeline.dart';
import '../common/guard.dart';
import 'agent_icons.dart';
import 'conversation_actions.dart';
import 'detail_panel_tabs.dart';
import 'effort_picker.dart';
import 'mode_picker.dart';
import 'model_picker.dart';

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
    final workspaceName = appState?.workspaces.where((item) => item.id == conversation.workspaceId).firstOrNull?.name;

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
      final selection = await showEffortPicker(context, anchor: anchor, agent: agent, current: conversation.effort);
      if (selection == null || selection == (conversation.effort ?? '') || !context.mounted) return;
      await guardApi(
        context,
        () => ref.read(appStateProvider.notifier).configureConversation(conversation.id, effort: selection),
      );
    }

    return DetailPanelBody(
      conversation: conversation,
      agent: agent,
      workspaceName: workspaceName,
      entries: timeline.entries,
      conversationRunning: conversation.status == 'running',
      tab: panel.tab,
      onTab: (tab) => ref.read(detailPanelProvider.notifier).selectTab(tab),
      onClose: () => ref.read(detailPanelProvider.notifier).close(),
      onRename: () => renameConversationFlow(context, ref, conversation),
      // ACP 驱动不消费 model；无权限模式的 Agent 不显示该行
      onPickModel: agent == null || conversation.kind == acpKind ? null : pickModel,
      onPickMode: agent == null || agent.permissionModes.isEmpty ? null : pickMode,
      onPickEffort: agent == null || conversation.kind == acpKind || agent.efforts.isEmpty ? null : pickEffort,
      onOpenAgentSettings: (_) {
        ref.read(shellPageProvider.notifier).select(shellPageSettings);
        ref.read(settingsSectionProvider.notifier).select(settingsSectionAgents);
      },
    );
  }
}

class DetailPanelBody extends StatelessWidget {
  const DetailPanelBody({
    required this.conversation,
    required this.agent,
    required this.workspaceName,
    required this.entries,
    required this.conversationRunning,
    required this.tab,
    required this.onTab,
    required this.onClose,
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
  final List<TimelineEntry> entries;
  final bool conversationRunning;
  final String tab;
  final ValueChanged<String> onTab;
  final VoidCallback onClose;
  final VoidCallback onRename;
  final void Function(Rect anchor)? onPickModel;
  final void Function(Rect anchor)? onPickMode;
  final void Function(Rect anchor)? onPickEffort;
  final void Function(Rect anchor)? onOpenAgentSettings;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final data = DetailData.from(entries, conversationRunning: conversationRunning);
    final available = [
      detailTabInfo,
      if (data.latestTodo != null) detailTabTodo,
      detailTabDiff,
      if (data.hasUsage) detailTabUsage,
    ];
    final active = available.contains(tab) ? tab : detailTabInfo;
    return Material(
      color: scheme.surface,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 8, 8, 2),
            child: Row(
              children: [
                Expanded(child: Text('对话详情', style: theme.textTheme.titleSmall)),
                IconButton(
                  tooltip: '关闭详情面板',
                  onPressed: onClose,
                  iconSize: 16,
                  padding: EdgeInsets.zero,
                  constraints: const BoxConstraints.tightFor(width: 28, height: 28),
                  style: IconButton.styleFrom(
                    backgroundColor: scheme.surfaceContainerHigh,
                    foregroundColor: scheme.onSurface,
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(7)),
                  ),
                  icon: const Icon(Icons.view_sidebar),
                ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 6, 8, 8),
            child: Row(
              children: [
                AgentIcon(agentId: conversation.agentId, kind: conversation.kind, size: 20, running: conversationRunning),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    agent?.label ?? conversation.agentId,
                    style: theme.textTheme.titleSmall?.copyWith(fontSize: 14),
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                IconButton(
                  tooltip: '重命名对话',
                  onPressed: onRename,
                  iconSize: 18,
                  visualDensity: VisualDensity.compact,
                  icon: Icon(Icons.edit_outlined, color: scheme.onSurfaceVariant),
                ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 0, 12, 10),
            child: Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                _chip(theme, active, detailTabInfo, '信息', Icons.info_outline),
                if (data.latestTodo != null) _chip(theme, active, detailTabTodo, '进度', Icons.checklist_rounded),
                _chip(theme, active, detailTabDiff, '改动 ${data.diffs.length}', Icons.difference_outlined),
                if (data.hasUsage) _chip(theme, active, detailTabUsage, '用量', Icons.bar_chart_rounded),
              ],
            ),
          ),
          const Divider(height: 1),
          Expanded(
            child: switch (active) {
              detailTabDiff => DiffTab(diffs: data.diffs),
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
          ),
        ],
      ),
    );
  }

  Widget _chip(ThemeData theme, String active, String id, String label, IconData icon) {
    final selected = active == id;
    final scheme = theme.colorScheme;
    final foreground = selected ? scheme.onSurface : scheme.onSurfaceVariant;
    return Material(
      color: selected ? scheme.surfaceContainerHigh : scheme.surface.withValues(alpha: 0),
      shape: StadiumBorder(side: selected ? BorderSide(color: scheme.primary.withValues(alpha: 0.22), width: 0.5) : BorderSide.none),
      child: InkWell(
        customBorder: const StadiumBorder(),
        onTap: () => onTab(id),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, size: 14, color: foreground),
              const SizedBox(width: 4),
              Text(label, style: TextStyle(fontSize: 11.5, color: foreground)),
            ],
          ),
        ),
      ),
    );
  }
}
