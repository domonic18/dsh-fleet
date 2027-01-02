import 'package:material_ui/material_ui.dart';

import '../../../client/turn_usage.dart';
import '../../../state/detail_data.dart';
import '../../../state/detail_panel.dart';
import '../../../state/diff_lines.dart';
import '../../../state/timeline.dart';
import '../../../state/todo_list.dart';
import '../../../state/turn_groups.dart';
import '../../../state/usage_labels.dart';
import '../../common/widgets.dart';
import '../../theme/status_colors.dart';
import 'detail_panel_frame.dart';
import '../diff_card.dart';
import '../todo_card.dart';

/// 详情面板可用 tab 与回落后的当前 tab（无对应数据的 tab 隐藏并回落到信息页）；files = 会话有工作目录才给文件树
({List<DetailPanelTab> tabs, DetailTab active}) buildDetailTabs(
  DetailData data,
  DetailTab requested, {
  bool files = false,
}) {
  final available = [
    DetailTab.info,
    if (data.latestTodo != null) DetailTab.todo,
    DetailTab.diff,
    if (files) DetailTab.files,
    if (data.hasUsage) DetailTab.usage,
  ];
  return (
    tabs: [
      const DetailPanelTab(DetailTab.info, label: '信息', icon: Icons.info_outline),
      if (data.latestTodo != null) const DetailPanelTab(DetailTab.todo, label: '进度', icon: Icons.checklist_rounded),
      DetailPanelTab(DetailTab.diff, label: '改动 ${data.diffs.length}', icon: Icons.difference_outlined),
      if (files) const DetailPanelTab(DetailTab.files, label: '文件', icon: Icons.snippet_folder_outlined),
      if (data.hasUsage) const DetailPanelTab(DetailTab.usage, label: '用量', icon: Icons.bar_chart_rounded),
    ],
    active: available.contains(requested) ? requested : DetailTab.info,
  );
}

class DiffTab extends StatelessWidget {
  const DiffTab({required this.diffs, super.key});

  final List<DiffInfo> diffs;

  @override
  Widget build(BuildContext context) {
    if (diffs.isEmpty) {
      return const EmptyView('暂无改动', icon: Icons.difference_outlined);
    }
    return ListView.builder(
      padding: const EdgeInsets.all(8),
      itemCount: diffs.length,
      itemBuilder: (context, index) => _DiffRow(diffs[index]),
    );
  }
}

class _DiffRow extends StatelessWidget {
  const _DiffRow(this.diff);

  final DiffInfo diff;

  @override
  Widget build(BuildContext context) {
    final result = computeDiff(diff.oldText, diff.newText);
    return InkWell(
      borderRadius: BorderRadius.circular(8),
      onTap: () => showDiffDialog(context, diff),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 8),
        child: Row(
          children: [
            const Icon(Icons.difference_outlined, size: 16),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                diff.path,
                style: const TextStyle(fontFamily: 'monospace', fontSize: 12.5),
                overflow: TextOverflow.ellipsis,
              ),
            ),
            Text(
              '+${result.added}',
              style: TextStyle(fontSize: 12, fontFamily: 'monospace', color: AppStatusColors.of(context).ok),
            ),
            const SizedBox(width: 6),
            Text(
              '−${result.removed}',
              style: TextStyle(fontSize: 12, fontFamily: 'monospace', color: Theme.of(context).colorScheme.error),
            ),
          ],
        ),
      ),
    );
  }
}

class UsageTab extends StatelessWidget {
  const UsageTab({required this.groups, required this.total, required this.totalSteps, super.key});

  final List<TurnGroup> groups;
  final TurnUsage total;
  final int totalSteps;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final muted = theme.textTheme.labelSmall?.copyWith(color: theme.colorScheme.onSurfaceVariant);
    return ListView(
      padding: const EdgeInsets.all(12),
      children: [
        for (var i = 0; i < groups.length; i++)
          if (groups[i].usage case final usage?)
            Tooltip(
              message: usage.describe(),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 6),
                child: Row(
                  children: [
                    Expanded(child: Text('第 ${i + 1} 回合', style: theme.textTheme.bodySmall)),
                    Text(usage.formatSummary(groups[i].toolCount), style: muted),
                  ],
                ),
              ),
            ),
        const Divider(height: 17),
        Tooltip(
          message: total.describe(),
          child: Row(
            children: [
              Expanded(
                child: Text('合计', style: theme.textTheme.bodySmall?.copyWith(fontWeight: FontWeight.w600)),
              ),
              Text(total.formatSummary(totalSteps), style: muted),
            ],
          ),
        ),
      ],
    );
  }
}

class TodoTab extends StatelessWidget {
  const TodoTab({required this.todos, super.key});

  final List<TodoItem> todos;

  @override
  Widget build(BuildContext context) {
    return ListView(padding: const EdgeInsets.all(12), children: [TodoCard(todos)]);
  }
}
