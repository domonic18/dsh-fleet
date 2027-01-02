import 'package:material_ui/material_ui.dart';

import '../../state/timeline.dart';
import '../../state/usage_labels.dart';
import '../../state/turn_groups.dart';
import '../theme/status_colors.dart';
import 'cards.dart';
import 'request_cards.dart';

/// 已结束回合的过程摘要：折叠成一行「已完成 · N 次工具调用 · N 条消息」+ 统计脚注，展开按序还原过程条目
class TurnSummaryCard extends StatefulWidget {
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
  State<TurnSummaryCard> createState() => _TurnSummaryCardState();
}

class _TurnSummaryCardState extends State<TurnSummaryCard> {
  bool _expanded = false;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = AppStatusColors.of(context);
    final group = widget.group;
    final muted = theme.colorScheme.onSurfaceVariant;
    final (icon, tint, prefix) = switch (group.status) {
      TurnStatus.error => (Icons.error_outline, colors.failed, '失败'),
      TurnStatus.interrupted => (Icons.pause_circle_outline, colors.pending, '中断'),
      TurnStatus.cancelled => (Icons.cancel_outlined, colors.muted, '已取消'),
      TurnStatus.ok => (Icons.check_circle_outline, colors.ok, '已完成'),
    };
    final questionCount = group.process.where((entry) => entry.item.kind == ItemKind.question).length;
    final parts = [
      prefix,
      if (group.toolCount > 0) '${group.toolCount} 次工具调用',
      if (group.messageCount > 0) '${group.messageCount} 条消息',
      if (group.approvalCount > 0) '${group.approvalCount} 次审批',
      if (questionCount > 0) '$questionCount 次提问',
    ];
    final usage = group.finished ? group.usage : null;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // 无卡片底：dsh-Go 的扁平摘要行，展开后才露出过程条目
          InkWell(
            borderRadius: BorderRadius.circular(8),
            onTap: () => setState(() => _expanded = !_expanded),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 6),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Icon(icon, size: 16, color: tint),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          parts.join(' · '),
                          style: theme.textTheme.bodyMedium?.copyWith(fontSize: 13, color: muted),
                        ),
                      ),
                      Icon(_expanded ? Icons.expand_less : Icons.expand_more, size: 18, color: muted),
                    ],
                  ),
                  if (usage != null)
                    Padding(
                      padding: const EdgeInsets.only(left: 24, top: 2),
                      child: Tooltip(
                        message: usage.describe(),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              usage.formatSummary(group.toolCount),
                              style: theme.textTheme.labelSmall?.copyWith(color: muted),
                            ),
                            Icon(Icons.chevron_right_rounded, size: 14, color: muted),
                          ],
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
          if (_expanded)
            Padding(
              padding: const EdgeInsets.fromLTRB(8, 2, 8, 6),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  for (final entry in group.process)
                    TimelineCard(
                      entry,
                      conversationId: widget.conversationId,
                      onRespond: widget.onRespond,
                      conversationRunning: widget.conversationRunning,
                    ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}
