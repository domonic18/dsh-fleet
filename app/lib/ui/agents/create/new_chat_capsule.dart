import 'package:material_ui/material_ui.dart';

/// 新建对话页的圆角胶囊下拉按钮
class NewChatCapsule extends StatelessWidget {
  const NewChatCapsule({required this.label, required this.items, required this.onSelected, this.icon, super.key});

  final String label;
  final IconData? icon;
  final List<PopupMenuEntry<String>> items;
  final void Function(String value) onSelected;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return PopupMenuButton<String>(
      onSelected: onSelected,
      itemBuilder: (context) => items,
      child: Container(
        height: 30,
        padding: const EdgeInsets.symmetric(horizontal: 12),
        decoration: BoxDecoration(
          color: scheme.surfaceContainer,
          borderRadius: BorderRadius.circular(999),
          border: Border.all(color: scheme.outlineVariant),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (icon != null) ...[Icon(icon, size: 15, color: scheme.onSurfaceVariant), const SizedBox(width: 6)],
            Flexible(
              child: Text(label, style: Theme.of(context).textTheme.bodySmall, overflow: TextOverflow.ellipsis),
            ),
            const SizedBox(width: 4),
            Icon(Icons.arrow_drop_down, size: 16, color: scheme.onSurfaceVariant),
          ],
        ),
      ),
    );
  }
}
