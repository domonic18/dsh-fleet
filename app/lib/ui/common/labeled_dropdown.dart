import 'package:material_ui/material_ui.dart';

/// 纯受控下拉（带 label 边框）：value 完全由外部传入，外部不改 value 时菜单关闭即回滚显示，无需换 key
class LabeledDropdown<T> extends StatelessWidget {
  const LabeledDropdown({
    required this.label,
    required this.value,
    required this.items,
    required this.onChanged,
    this.isExpanded = false,
    this.selectedItemBuilder,
    super.key,
  });

  final String label;
  final T? value;
  final List<DropdownMenuItem<T>> items;
  final ValueChanged<T?> onChanged;
  final bool isExpanded;
  final List<Widget> Function(BuildContext)? selectedItemBuilder;

  @override
  Widget build(BuildContext context) => InputDecorator(
    decoration: InputDecoration(labelText: label),
    isEmpty: false,
    child: DropdownButtonHideUnderline(
      child: DropdownButton<T>(
        isDense: true,
        value: value,
        isExpanded: isExpanded,
        items: items,
        onChanged: onChanged,
        selectedItemBuilder: selectedItemBuilder,
      ),
    ),
  );
}
