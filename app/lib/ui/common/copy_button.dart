import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

class CopyButton extends StatefulWidget {
  const CopyButton(this.text, {this.tooltip = '复制', super.key});

  final String text;
  final String tooltip;

  @override
  State<CopyButton> createState() => _CopyButtonState();
}

class _CopyButtonState extends State<CopyButton> {
  static const _resetAfter = Duration(milliseconds: 1200);
  bool _copied = false;

  Future<void> _copy() async {
    await Clipboard.setData(ClipboardData(text: widget.text));
    if (!mounted) return;
    setState(() => _copied = true);
    await Future<void>.delayed(_resetAfter);
    if (mounted) setState(() => _copied = false);
  }

  @override
  Widget build(BuildContext context) {
    return IconButton(
      icon: Icon(_copied ? Icons.check : Icons.copy_outlined, size: 16),
      tooltip: _copied ? '已复制' : widget.tooltip,
      padding: EdgeInsets.zero,
      constraints: const BoxConstraints(minWidth: 28, minHeight: 28),
      visualDensity: VisualDensity.compact,
      color: _copied ? Theme.of(context).colorScheme.primary : Theme.of(context).colorScheme.outline,
      onPressed: _copied ? null : _copy,
    );
  }
}
