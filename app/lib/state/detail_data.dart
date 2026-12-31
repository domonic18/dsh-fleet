import '../client/turn_usage.dart';
import 'timeline.dart';
import 'todo_list.dart';
import 'turn_groups.dart';

/// 右侧详情面板的聚合数据：从内存时间线一次算出改动、进度、计数与用量合计（纯 Dart，可单测）
class DetailData {
  DetailData._({
    required this.groups,
    required this.diffs,
    required this.latestTodo,
    required this.turns,
    required this.tools,
    required this.finishedTools,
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
        case ItemKind.tool:
          tools += 1;
          final diff = item.diff;
          if (diff != null) diffs.add(diff);
          if (item.toolName == 'TodoWrite') {
            final todos = parseTodos(item.input);
            if (todos != null) latestTodo = todos;
          }
        case ItemKind.approval:
          approvals += 1;
        case ItemKind.question:
          questions += 1;
        case ItemKind.assistant || ItemKind.reasoning || ItemKind.notice || ItemKind.error:
          break;
      }
    }
    return DetailData._(
      groups: groups,
      diffs: diffs,
      latestTodo: latestTodo,
      turns: groups.length,
      tools: tools,
      finishedTools: finishedToolsIn(entries),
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
  // 已收尾的工具条目数：文件树据此判断何时刷新
  final int finishedTools;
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
