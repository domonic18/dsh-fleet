import 'package:material_ui/material_ui.dart';

import '../../common/anchored_menu.dart';

/// 详情弹窗与右侧详情面板共用的键值行
class DetailRow extends StatelessWidget {
  const DetailRow(this.label, this.value, {this.hint, this.selectable = false, super.key});

  final String label;
  final String value;
  final String? hint;
  final bool selectable;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final muted =
        theme.textTheme.labelSmall?.copyWith(color: theme.colorScheme.onSurfaceVariant) ??
        TextStyle(fontSize: 11, color: theme.colorScheme.onSurfaceVariant);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 2),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(width: 76, child: Text(label, style: muted)),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                if (selectable)
                  SelectableText(value, style: const TextStyle(fontSize: 13))
                else
                  Text(value, style: const TextStyle(fontSize: 13)),
                if (hint != null) Text(hint!, style: muted),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// 回合/工具/审批/提问统计行：详情弹窗与信息页共用
class DetailCounts extends StatelessWidget {
  const DetailCounts({
    required this.turns,
    required this.tools,
    required this.approvals,
    required this.questions,
    super.key,
  });

  final int turns;
  final int tools;
  final int approvals;
  final int questions;

  @override
  Widget build(BuildContext context) =>
      Text('回合 $turns · 工具 $tools · 审批 $approvals · 提问 $questions', style: const TextStyle(fontSize: 13));
}

/// dsh-Go 式行：前置图标 + 标签 + 右侧值；可点时带 chevron，点击回传本行在 Overlay 里的矩形供锚定菜单定位
class DetailActionRow extends StatelessWidget {
  const DetailActionRow({required this.icon, required this.label, required this.value, this.onTap, super.key});

  final IconData icon;
  final String label;
  final String value;
  final void Function(Rect anchor)? onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final onTap = this.onTap;
    return InkWell(
      onTap: onTap == null
          ? null
          : () {
              final anchor = anchorRect(context);
              if (anchor != null) onTap(anchor);
            },
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
        child: Row(
          children: [
            Icon(icon, size: 18, color: scheme.onSurfaceVariant),
            const SizedBox(width: 12),
            Text(label, style: theme.textTheme.bodyMedium?.copyWith(fontSize: 13.5)),
            const SizedBox(width: 12),
            Expanded(
              child: Text(
                value,
                textAlign: TextAlign.right,
                style: theme.textTheme.bodySmall?.copyWith(fontSize: 13, color: scheme.onSurfaceVariant),
                overflow: TextOverflow.ellipsis,
              ),
            ),
            if (onTap != null) ...[
              const SizedBox(width: 4),
              Icon(Icons.chevron_right_rounded, size: 18, color: scheme.onSurfaceVariant),
            ],
          ],
        ),
      ),
    );
  }
}
