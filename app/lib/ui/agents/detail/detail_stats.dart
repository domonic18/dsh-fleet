import 'package:material_ui/material_ui.dart';

import '../../../state/detail_data.dart';
import '../../../state/usage_labels.dart';

/// 详情面板的统计卡（仿 dsh-Go）：时长 / 步骤 / 改动文件 / tokens 每秒四项 + 「已用 N tokens · 命中 X%」。
/// 上下文占用条需要模型上下文窗口，服务端未采集，暂不渲染。
class DetailStatsCard extends StatelessWidget {
  const DetailStatsCard({required this.data, super.key});

  final DetailData data;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final muted = theme.textTheme.labelSmall?.copyWith(color: scheme.onSurfaceVariant);
    final usage = data.totalUsage;
    final hit = usage?.cacheHitPercent;
    return Card(
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                _Metric(value: usage?.durationMs == null ? '—' : usage!.formatDuration(), label: '时长', muted: muted),
                _Metric(value: '${data.totalSteps}', label: '步骤', muted: muted),
                _Metric(value: '${data.diffs.length}', label: '改动文件', muted: muted),
                _Metric(value: usage?.formatOutputRate() ?? '—', label: 'tokens/秒', muted: muted),
              ],
            ),
            if (usage != null && usage.totalTokens > 0) ...[
              const SizedBox(height: 12),
              Text(
                [
                  '已用 ${usage.formatTokens()} tokens',
                  if (hit != null) '命中 $hit%',
                  if (usage.formatCost() case final cost?) '费用 $cost',
                ].join(' · '),
                style: theme.textTheme.bodySmall?.copyWith(fontSize: 12.5, color: scheme.onSurfaceVariant),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _Metric extends StatelessWidget {
  const _Metric({required this.value, required this.label, required this.muted});

  final String value;
  final String label;
  final TextStyle? muted;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Expanded(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(value, style: theme.textTheme.titleMedium?.copyWith(fontSize: 17, fontWeight: FontWeight.w600)),
          const SizedBox(height: 2),
          Text(label, style: muted),
        ],
      ),
    );
  }
}
