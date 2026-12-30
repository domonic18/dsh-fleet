import 'dart:convert';

import 'package:material_ui/material_ui.dart';

import '../theme/status_colors.dart';

String statusLabel(String status) => switch (status) {
  'running' => '运行中',
  'pending' => '待处理',
  'idle' => '空闲',
  'ready' => '就绪',
  'done' || 'resolved' || 'answered' || 'ok' => '完成',
  'failed' || 'error' => '失败',
  'interrupted' => '中断',
  'cancelled' => '已取消',
  _ => status,
};

Color statusColor(BuildContext context, String status) {
  final colors = AppStatusColors.of(context);
  return switch (status) {
    'running' => colors.running,
    'pending' => colors.pending,
    'done' || 'resolved' || 'answered' || 'ok' || 'ready' => colors.ok,
    'failed' || 'error' => colors.failed,
    _ => colors.muted,
  };
}

class StatusChip extends StatelessWidget {
  const StatusChip(this.status, {super.key});

  final String status;

  @override
  Widget build(BuildContext context) {
    final color = statusColor(context, status);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
      decoration: BoxDecoration(color: color.withValues(alpha: 0.15), borderRadius: BorderRadius.circular(999)),
      child: Text(statusLabel(status), style: TextStyle(color: color, fontSize: 11, height: 1.3)),
    );
  }
}

class StatusDot extends StatelessWidget {
  const StatusDot(this.status, {super.key});

  final String status;

  @override
  Widget build(BuildContext context) {
    final color = statusColor(context, status);
    final live = status == 'running' || status == 'pending';
    return Container(
      width: 8,
      height: 8,
      decoration: BoxDecoration(
        color: color,
        shape: BoxShape.circle,
        boxShadow: live ? [BoxShadow(color: color.withValues(alpha: 0.6), blurRadius: 5)] : null,
      ),
    );
  }
}

class JsonCard extends StatelessWidget {
  const JsonCard(this.data, {super.key});

  final Object? data;

  @override
  Widget build(BuildContext context) {
    return Card(
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.all(8),
        child: SelectableText(
          const JsonEncoder.withIndent('  ').convert(data),
          style: TextStyle(fontFamily: 'monospace', fontSize: 12, color: Theme.of(context).colorScheme.onSurfaceVariant),
        ),
      ),
    );
  }
}

class BannerCard extends StatelessWidget {
  const BannerCard({required this.icon, required this.title, this.body, this.trailing, this.color, super.key});

  final IconData icon;
  final String title;
  final String? body;
  final Widget? trailing;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final tint = color ?? theme.colorScheme.primary;
    final body = this.body;
    return Card(
      margin: const EdgeInsets.symmetric(vertical: 6),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(icon, size: 18, color: tint),
                const SizedBox(width: 8),
                Expanded(child: Text(title, style: theme.textTheme.titleSmall)),
                ?trailing,
              ],
            ),
            if (body != null && body.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 6),
                child: SelectableText(body, style: theme.textTheme.bodySmall),
              ),
          ],
        ),
      ),
    );
  }
}

/// 左侧强调条的卡片：审批/提问等需要视觉上「凸出」的条目
class AccentCard extends StatelessWidget {
  const AccentCard({required this.accent, required this.child, this.margin = const EdgeInsets.symmetric(vertical: 6), super.key});

  final Color accent;
  final Widget child;
  final EdgeInsetsGeometry margin;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      margin: margin,
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        color: scheme.surfaceContainerLow,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: scheme.outlineVariant),
      ),
      // 列表项高度无界：强调条只能用 Stack + Positioned 贴合内容高度；Row(crossAxisAlignment: stretch) 会把 h=Infinity 当紧约束传给子项，滚动范围变无穷后整条时间线空白且滚不回来
      child: Stack(
        children: [
          Padding(padding: const EdgeInsets.only(left: 3), child: child),
          Positioned(left: 0, top: 0, bottom: 0, width: 3, child: ColoredBox(color: accent)),
        ],
      ),
    );
  }
}

class SectionLabel extends StatelessWidget {
  const SectionLabel(this.label, {super.key});

  final String label;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(10, 14, 10, 6),
      child: Text(
        label,
        style: theme.textTheme.labelSmall?.copyWith(
          fontSize: 12,
          color: theme.colorScheme.onSurfaceVariant,
          fontWeight: FontWeight.w600,
          letterSpacing: 0.8,
        ),
      ),
    );
  }
}

/// 阅读列的一行：滚动列表本身铺满工作区（滚动条留在右缘，dsh-Go 式），行内容再居中限宽
class ReadingRow extends StatelessWidget {
  const ReadingRow(this.child, {this.maxWidth = 720, super.key});

  final Widget child;
  final double maxWidth;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: ConstrainedBox(
        constraints: BoxConstraints(maxWidth: maxWidth),
        // 撑满限宽：让子项拿到紧约束，短文本也靠列左对齐而不是居中
        child: SizedBox(
          width: double.infinity,
          child: Padding(padding: const EdgeInsets.symmetric(horizontal: 16), child: child),
        ),
      ),
    );
  }
}

class EmptyView extends StatelessWidget {
  const EmptyView(this.text, {super.key, this.icon = Icons.inbox_outlined, this.onRetry});

  final String text;
  final IconData icon;

  /// 给「流已终态停止」这类靠重新建流才能恢复的失败态：有值才显示重试按钮
  final VoidCallback? onRetry;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 48, color: theme.colorScheme.outline),
          const SizedBox(height: 8),
          Text(text, style: theme.textTheme.bodyMedium?.copyWith(color: theme.colorScheme.outline)),
          if (onRetry != null) ...[const SizedBox(height: 12), OutlinedButton(onPressed: onRetry, child: const Text('重试'))],
        ],
      ),
    );
  }
}
