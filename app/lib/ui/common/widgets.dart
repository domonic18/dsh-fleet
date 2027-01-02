import 'package:material_ui/material_ui.dart';

import '../../client/dto.dart';
import '../../state/timeline.dart';
import '../theme/status_colors.dart';

String statusLabel(ConversationStatus status) => switch (status) {
  ConversationStatus.running => '运行中',
  ConversationStatus.idle => '空闲',
  ConversationStatus.error => '失败',
};

String itemStatusLabel(ItemStatus status) => switch (status) {
  ItemStatus.running => '运行中',
  ItemStatus.pending => '待处理',
  ItemStatus.done || ItemStatus.resolved || ItemStatus.answered => '完成',
  ItemStatus.failed || ItemStatus.error => '失败',
  ItemStatus.interrupted => '中断',
  ItemStatus.cancelled => '已取消',
  ItemStatus.unknown => '未知',
};

/// 状态标识的色调：对话状态与条目状态各自折算成这五种之一
enum StatusTone { running, pending, ok, failed, muted }

Color _toneColor(BuildContext context, StatusTone tone) {
  final colors = AppStatusColors.of(context);
  return switch (tone) {
    StatusTone.running => colors.running,
    StatusTone.pending => colors.pending,
    StatusTone.ok => colors.ok,
    StatusTone.failed => colors.failed,
    StatusTone.muted => colors.muted,
  };
}

StatusTone _conversationTone(ConversationStatus status) => switch (status) {
  ConversationStatus.running => StatusTone.running,
  ConversationStatus.idle => StatusTone.muted,
  ConversationStatus.error => StatusTone.failed,
};

StatusTone _itemTone(ItemStatus status) => switch (status) {
  ItemStatus.running => StatusTone.running,
  ItemStatus.pending => StatusTone.pending,
  ItemStatus.done || ItemStatus.resolved || ItemStatus.answered => StatusTone.ok,
  ItemStatus.failed || ItemStatus.error => StatusTone.failed,
  ItemStatus.cancelled || ItemStatus.interrupted || ItemStatus.unknown => StatusTone.muted,
};

class StatusChip extends StatelessWidget {
  const StatusChip._(this._label, this._tone, {super.key});

  factory StatusChip.item(ItemStatus status, {Key? key}) =>
      StatusChip._(itemStatusLabel(status), _itemTone(status), key: key);

  factory StatusChip.conversation(ConversationStatus status, {Key? key}) =>
      StatusChip._(statusLabel(status), _conversationTone(status), key: key);

  final String _label;
  final StatusTone _tone;

  @override
  Widget build(BuildContext context) {
    final color = _toneColor(context, _tone);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
      decoration: BoxDecoration(color: color.withValues(alpha: 0.15), borderRadius: BorderRadius.circular(999)),
      child: Text(_label, style: TextStyle(color: color, fontSize: 11, height: 1.3)),
    );
  }
}

class StatusDot extends StatelessWidget {
  const StatusDot.tone(StatusTone tone, {super.key}) : _tone = tone;

  factory StatusDot.item(ItemStatus status, {Key? key}) => StatusDot.tone(_itemTone(status), key: key);

  factory StatusDot.conversation(ConversationStatus status, {Key? key}) =>
      StatusDot.tone(_conversationTone(status), key: key);

  final StatusTone _tone;

  StatusTone get tone => _tone;

  @override
  Widget build(BuildContext context) {
    final color = _toneColor(context, _tone);
    final live = _tone == StatusTone.running || _tone == StatusTone.pending;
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
  const AccentCard({
    required this.accent,
    required this.child,
    this.margin = const EdgeInsets.symmetric(vertical: 6),
    super.key,
  });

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

/// 会话内容区的版心宽度：时间线行、输入区、TODO 条共用
const double readingWidth = 720;

/// 阅读列的一行：滚动列表本身铺满工作区（滚动条留在右缘，dsh-Go 式），行内容再居中限宽
class ReadingRow extends StatelessWidget {
  const ReadingRow(this.child, {this.maxWidth = readingWidth, super.key});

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
          if (onRetry != null) ...[
            const SizedBox(height: 12),
            OutlinedButton(onPressed: onRetry, child: const Text('重试')),
          ],
        ],
      ),
    );
  }
}
