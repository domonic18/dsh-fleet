import 'package:material_ui/material_ui.dart';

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
