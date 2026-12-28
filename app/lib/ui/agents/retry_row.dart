import 'package:material_ui/material_ui.dart';

/// 失败/取消回合末尾的「重试」：原样重发本回合用户消息
class RetryRow extends StatelessWidget {
  const RetryRow({required this.onRetry, super.key});

  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Align(
      alignment: Alignment.centerLeft,
      child: TextButton.icon(
        onPressed: onRetry,
        style: TextButton.styleFrom(
          foregroundColor: theme.colorScheme.primary,
          padding: const EdgeInsets.symmetric(horizontal: 12),
          visualDensity: VisualDensity.compact,
        ),
        icon: const Icon(Icons.refresh, size: 16),
        label: const Text('重试'),
      ),
    );
  }
}
