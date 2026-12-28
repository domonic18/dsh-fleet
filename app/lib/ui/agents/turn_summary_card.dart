import 'package:material_ui/material_ui.dart';

import '../../state/turn_groups.dart';
import '../theme/status_colors.dart';
import 'cards.dart';
import 'request_cards.dart';

/// 已结束回合的过程摘要：折叠成一行「已完成 · N 次工具调用 · N 条消息」，展开按序还原过程条目
class TurnSummaryCard extends StatelessWidget {
  const TurnSummaryCard(
    this.group, {
    required this.conversationId,
    required this.onRespond,
    required this.conversationRunning,
    super.key,
  });

  final TurnGroup group;
  final String conversationId;
  final RespondCallback onRespond;
  final bool conversationRunning;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = AppStatusColors.of(context);
    final (icon, tint, prefix) = switch (group.status) {
      'error' => (Icons.error_outline, colors.failed, '失败'),
      'interrupted' => (Icons.pause_circle_outlined, colors.pending, '中断'),
      'cancelled' => (Icons.cancel_outlined, colors.muted, '已取消'),
      _ => (Icons.check_circle_outline, colors.ok, '已完成'),
    };
    final questionCount = group.process.where((entry) => entry.item.kind == 'question').length;
    final parts = [
      prefix,
      if (group.toolCount > 0) '${group.toolCount} 次工具调用',
      if (group.messageCount > 0) '${group.messageCount} 条消息',
      if (group.approvalCount > 0) '${group.approvalCount} 次审批',
      if (questionCount > 0) '$questionCount 次提问',
    ];
    return Card(
      margin: const EdgeInsets.symmetric(vertical: 4),
      child: ExpansionTile(
        dense: true,
        initiallyExpanded: false,
        tilePadding: const EdgeInsets.symmetric(horizontal: 12),
        leading: Icon(icon, size: 18, color: tint),
        title: Text(parts.join(' · '), style: theme.textTheme.bodyMedium?.copyWith(fontSize: 13, color: theme.colorScheme.onSurfaceVariant)),
        iconColor: theme.colorScheme.onSurfaceVariant,
        collapsedIconColor: theme.colorScheme.onSurfaceVariant,
        childrenPadding: const EdgeInsets.only(bottom: 8),
        children: [
          for (final entry in group.process)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 8),
              child: TimelineCard(
                entry,
                conversationId: conversationId,
                onRespond: onRespond,
                conversationRunning: conversationRunning,
              ),
            ),
        ],
      ),
    );
  }
}
