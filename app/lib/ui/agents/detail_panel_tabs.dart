import 'package:material_ui/material_ui.dart';

import '../../client/dto.dart';
import '../../client/turn_usage.dart';
import '../../state/diff_lines.dart';
import '../../state/timeline.dart';
import '../../state/todo_list.dart';
import '../../state/turn_groups.dart';
import '../common/widgets.dart';
import '../theme/status_colors.dart';
import 'detail_rows.dart';
import 'diff_card.dart';
import 'todo_card.dart';

/// 右侧详情面板的聚合数据：从内存时间线一次算出改动、进度、计数与用量合计
class DetailData {
  DetailData._({
    required this.groups,
    required this.diffs,
    required this.latestTodo,
    required this.turns,
    required this.tools,
    required this.approvals,
    required this.questions,
    required this.totalUsage,
  });

  factory DetailData.from(List<TimelineEntry> entries, {required bool conversationRunning}) {
    final groups = groupTurns(entries, conversationRunning: conversationRunning);
    final diffs = <DiffInfo>[];
    List<TodoItem>? latestTodo;
    var tools = 0;
    var approvals = 0;
    var questions = 0;
    for (final entry in entries) {
      if (entry is! ItemEntry) continue;
      final item = entry.item;
      switch (item.kind) {
        case 'tool':
          tools += 1;
          final diff = item.diff;
          if (diff != null) diffs.add(diff);
          if (item.toolName == 'TodoWrite') {
            final todos = parseTodos(item.input);
            if (todos != null) latestTodo = todos;
          }
        case 'approval':
          approvals += 1;
        case 'question':
          questions += 1;
      }
    }
    return DetailData._(
      groups: groups,
      diffs: diffs,
      latestTodo: latestTodo,
      turns: groups.length,
      tools: tools,
      approvals: approvals,
      questions: questions,
      totalUsage: _sumUsages(groups.map((group) => group.usage).whereType<TurnUsage>()),
    );
  }

  final List<TurnGroup> groups;
  final List<DiffInfo> diffs;
  final List<TodoItem>? latestTodo;
  final int turns;
  final int tools;
  final int approvals;
  final int questions;
  final TurnUsage? totalUsage;

  bool get hasUsage => groups.any((group) => group.usage != null);

  int get totalSteps => groups.fold(0, (sum, group) => sum + group.toolCount);

  static TurnUsage? _sumUsages(Iterable<TurnUsage> usages) {
    final list = usages.toList();
    if (list.isEmpty) return null;
    int? sum(int? Function(TurnUsage usage) pick) {
      var total = 0;
      var any = false;
      for (final usage in list) {
        final value = pick(usage);
        if (value != null) {
          total += value;
          any = true;
        }
      }
      return any ? total : null;
    }

    var cost = 0.0;
    var hasCost = false;
    for (final usage in list) {
      final value = usage.costUsd;
      if (value != null) {
        cost += value;
        hasCost = true;
      }
    }
    return TurnUsage(
      durationMs: sum((usage) => usage.durationMs),
      inputTokens: sum((usage) => usage.inputTokens),
      outputTokens: sum((usage) => usage.outputTokens),
      cacheReadTokens: sum((usage) => usage.cacheReadTokens),
      cacheCreationTokens: sum((usage) => usage.cacheCreationTokens),
      costUsd: hasCost ? cost : null,
    );
  }
}

class InfoTab extends StatelessWidget {
  const InfoTab({
    required this.conversation,
    required this.agent,
    required this.workspaceName,
    required this.data,
    super.key,
  });

  final ConversationRecord conversation;
  final CatalogItem? agent;
  final String? workspaceName;
  final DetailData data;

  @override
  Widget build(BuildContext context) {
    final model = conversation.model ?? agent?.defaultModel ?? '默认';
    final permissionMode = conversation.permissionMode ?? agent?.defaultPermissionMode ?? '默认';
    return ListView(
      padding: const EdgeInsets.all(12),
      children: [
        DetailRow('工作区', workspaceName ?? conversation.workspaceId, hint: conversation.workspaceId),
        DetailRow('模型', model, hint: conversation.resolvedModel == null ? null : '实际 ${conversation.resolvedModel}'),
        DetailRow('权限模式', permissionMode),
        DetailRow('状态', statusLabel(conversation.status)),
        DetailRow('创建时间', conversation.createdAt),
        DetailRow('更新时间', conversation.updatedAt),
        DetailRow('对话 ID', conversation.id, selectable: true),
        const Divider(height: 24),
        Text(
          '回合 ${data.turns} · 工具 ${data.tools} · 审批 ${data.approvals} · 提问 ${data.questions}',
          style: const TextStyle(fontSize: 13),
        ),
      ],
    );
  }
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
      onTap: () => showDialog<void>(
        context: context,
        builder: (context) => AlertDialog(
          title: Text(diff.path, style: const TextStyle(fontFamily: 'monospace', fontSize: 14)),
          content: SizedBox(
            width: 640,
            child: SingleChildScrollView(child: DiffCard(diff, initiallyExpanded: true)),
          ),
          actions: [TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('关闭'))],
        ),
      ),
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
              Expanded(child: Text('合计', style: theme.textTheme.bodySmall?.copyWith(fontWeight: FontWeight.w600))),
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
