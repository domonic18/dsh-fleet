import 'package:material_ui/material_ui.dart';

/// 输入区上方的排队提示：排队 N 条 + 撤回
class QueueChip extends StatelessWidget {
  const QueueChip({required this.count, this.onWithdraw, super.key});

  final int count;
  final VoidCallback? onWithdraw;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.fromLTRB(10, 2, 2, 2),
      decoration: BoxDecoration(color: scheme.surfaceContainerHigh, borderRadius: BorderRadius.circular(14)),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(Icons.schedule_send_outlined, size: 14, color: scheme.onSurfaceVariant),
          const SizedBox(width: 6),
          Text('排队 $count 条', style: Theme.of(context).textTheme.bodySmall),
          TextButton(
            onPressed: onWithdraw,
            style: TextButton.styleFrom(
              minimumSize: const Size(0, 28),
              padding: const EdgeInsets.symmetric(horizontal: 8),
              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
            ),
            child: const Text('撤回'),
          ),
        ],
      ),
    );
  }
}
