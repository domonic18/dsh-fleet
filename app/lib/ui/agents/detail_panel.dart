import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../client/dto.dart';
import '../../state/app_state.dart';
import '../../state/conversation.dart';
import '../../state/detail_panel.dart';
import '../../state/timeline.dart';
import '../common/widgets.dart';
import 'detail_panel_tabs.dart';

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
    return DetailPanelBody(
      conversation: conversation,
      agent: agent,
      workspaceName: workspaceName,
      entries: timeline.entries,
      conversationRunning: conversation.status == 'running',
      tab: panel.tab,
      onTab: (tab) => ref.read(detailPanelProvider.notifier).selectTab(tab),
      onClose: () => ref.read(detailPanelProvider.notifier).close(),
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
    final model = conversation.resolvedModel ?? conversation.model ?? agent?.defaultModel ?? '默认模型';
    return Material(
      color: scheme.surface,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 8, 8, 6),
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
            padding: const EdgeInsets.fromLTRB(12, 2, 12, 8),
            child: _AgentCard(conversation: conversation, agent: agent, model: model),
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
              _ => InfoTab(conversation: conversation, agent: agent, workspaceName: workspaceName, data: data),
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

class _AgentCard extends StatelessWidget {
  const _AgentCard({required this.conversation, required this.agent, required this.model});

  final ConversationRecord conversation;
  final CatalogItem? agent;
  final String model;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final muted = theme.textTheme.labelSmall?.copyWith(color: scheme.onSurfaceVariant);
    final live = agent?.available ?? false;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            StatusDot(live ? 'ready' : 'failed'),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                agent?.label ?? conversation.agentId,
                style: theme.textTheme.titleSmall,
                overflow: TextOverflow.ellipsis,
              ),
            ),
          ],
        ),
        const SizedBox(height: 4),
        Text('${conversation.kind} · ${conversation.agentId}', style: muted, overflow: TextOverflow.ellipsis),
        const SizedBox(height: 2),
        Text('模型：$model', style: muted, overflow: TextOverflow.ellipsis),
      ],
    );
  }
}
