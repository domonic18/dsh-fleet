import 'package:material_ui/material_ui.dart';

/// 单行文本输入对话框。控制器归对话框 State 所有：showDialog 返回时退场动画还在重建
/// TextField，此刻 dispose 会触发「used after being disposed」断言
class TextFieldDialog extends StatefulWidget {
  const TextFieldDialog({
    required this.title,
    required this.label,
    this.initial = '',
    this.maxLength,
    this.helperText,
    this.contentWidth,
    this.below,
    super.key,
  });

  final String title;
  final String label;
  final String initial;
  final int? maxLength;
  final String? helperText;
  final double? contentWidth;
  final Widget? below;

  @override
  State<TextFieldDialog> createState() => _TextFieldDialogState();
}

class _TextFieldDialogState extends State<TextFieldDialog> {
  late final _controller = TextEditingController(text: widget.initial);

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _submit(String value) => Navigator.of(context).pop(value.trim());

  @override
  Widget build(BuildContext context) {
    final field = TextField(
      controller: _controller,
      autofocus: true,
      maxLength: widget.maxLength,
      decoration: InputDecoration(labelText: widget.label, helperText: widget.helperText),
      onSubmitted: _submit,
    );
    final below = widget.below;
    return AlertDialog(
      title: Text(widget.title),
      content: below == null
          ? field
          : SizedBox(
              width: widget.contentWidth,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  field,
                  const SizedBox(height: 8),
                  Flexible(child: below),
                ],
              ),
            ),
      actions: [
        TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('取消')),
        FilledButton(onPressed: () => _submit(_controller.text), child: const Text('保存')),
      ],
    );
  }
}
