import 'package:material_ui/material_ui.dart';

import '../../client/turn_usage.dart';
import '../../state/timeline.dart';
import '../../state/turn_groups.dart';
import 'cards.dart';
import 'request_cards.dart';
import 'retry_row.dart';
import 'turn_summary_card.dart';

/// 回合 → 行：用户气泡、可见条目、末尾的过程摘要卡（展开才显示推理/工具/审批/提问）；
/// 操作行（复制/时间/统计）只挂在该回合最后一条助手回复；可重试的失败/取消回合末尾追加「重试」
List<Widget> buildTurnRows(
  List<TurnGroup> groups, {
  required String conversationId,
  required bool running,
  required RespondCallback onRespond,
  required void Function(TurnGroup group) onRetry,
}) {
  Widget card(
    TimelineEntry entry, {
    TurnUsage? usage,
    int toolCount = 0,
    DateTime? endedAt,
    bool showActions = false,
  }) => TimelineCard(
    entry,
    conversationId: conversationId,
    onRespond: onRespond,
    conversationRunning: running,
    usage: usage,
    toolCount: toolCount,
    endedAt: endedAt,
    showActions: showActions,
  );
  final rows = <Widget>[];
  for (final group in groups) {
    if (group.user case final user?) rows.add(card(user));
    ItemEntry? lastAssistant;
    for (final entry in group.visible.whereType<ItemEntry>()) {
      if (entry.item.kind == ItemKind.assistant) lastAssistant = entry;
    }
    for (final entry in group.visible) {
      final isLastAssistant = group.finished && identical(entry, lastAssistant);
      rows.add(
        card(
          entry,
          usage: isLastAssistant ? group.usage : null,
          toolCount: group.toolCount,
          endedAt: isLastAssistant ? group.endedAt : null,
          showActions: isLastAssistant,
        ),
      );
    }
    if (group.process.isNotEmpty) {
      rows.add(
        TurnSummaryCard(group, conversationId: conversationId, onRespond: onRespond, conversationRunning: running),
      );
    }
  }
  final retry = retryableGroup(groups, conversationRunning: running);
  if (retry != null) rows.add(RetryRow(onRetry: () => onRetry(retry)));
  return rows;
}
