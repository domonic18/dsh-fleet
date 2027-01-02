import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../../state/file_tree.dart';

/// 树内行内输入（新建文件 / 新建文件夹 / 重命名）：Enter 提交、Esc 取消、失焦时有改动才提交。
/// onSubmit 的 fromBlur 区分两种提交：回车提交失败后要把输入框还回去，失焦提交失败只提示
class FileTreeInlineInput extends StatefulWidget {
  const FileTreeInlineInput({
    required this.kind,
    required this.depth,
    required this.onSubmit,
    required this.onCancel,
    this.initialName = '',
    this.autofocus = true,
    super.key,
  });

  final FileTreeInputKind kind;
  final int depth;
  final String initialName;
  final bool autofocus;
  final void Function(String value, {required bool fromBlur}) onSubmit;
  final VoidCallback onCancel;

  @override
  State<FileTreeInlineInput> createState() => _FileTreeInlineInputState();
}

class _FileTreeInlineInputState extends State<FileTreeInlineInput> {
  final _focusNode = FocusNode();
  // 重命名默认只选中主文件名：改扩展名的机会少
  late final _controller = TextEditingController.fromValue(
    TextEditingValue(text: widget.initialName, selection: _initialSelection),
  );
  bool _settled = false;

  TextSelection get _initialSelection {
    final dot = widget.initialName.lastIndexOf('.');
    return TextSelection(baseOffset: 0, extentOffset: dot > 0 ? dot : widget.initialName.length);
  }

  @override
  void dispose() {
    _controller.dispose();
    _focusNode.dispose();
    super.dispose();
  }

  @override
  void initState() {
    super.initState();
    // TextField 的 autofocus 只在整条 FocusScope 还没人拿过焦点时生效；用户点过输入框后这里必须显式抢焦点
    if (widget.autofocus) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _focusNode.requestFocus();
      });
    }
  }

  void _submit({required bool fromBlur}) {
    if (_settled) return;
    final value = _controller.text;
    if (fromBlur && (value == widget.initialName || value.trim().isEmpty)) return _cancel();
    _settled = true;
    widget.onSubmit(value, fromBlur: fromBlur);
  }

  void _cancel() {
    if (_settled) return;
    _settled = true;
    widget.onCancel();
  }

  // 瞬时失焦（焦点很快回来）不算；行已被树刷新卸掉时也不提交半截名字
  void _onFocusChange(bool focused) {
    if (focused) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || _settled || _focusNode.hasFocus || _controller.value.composing.isValid) return;
      _submit(fromBlur: true);
    });
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return SizedBox(
      key: const Key('file-tree-inline-input'),
      height: 26,
      child: Padding(
        padding: EdgeInsets.only(left: 4 + widget.depth * 12.0, right: 8),
        child: Row(
          children: [
            SizedBox(
              width: 18,
              child: Center(
                child: Icon(
                  widget.kind == FileTreeInputKind.folder ? Icons.folder_outlined : Icons.insert_drive_file_outlined,
                  size: 15,
                  color: scheme.onSurfaceVariant,
                ),
              ),
            ),
            const SizedBox(width: 4),
            Expanded(
              child: Focus(
                canRequestFocus: false,
                onFocusChange: _onFocusChange,
                onKeyEvent: (node, event) {
                  if (event is KeyDownEvent && event.logicalKey == LogicalKeyboardKey.escape) {
                    _cancel();
                    return KeyEventResult.handled;
                  }
                  return KeyEventResult.ignored;
                },
                child: TextField(
                  focusNode: _focusNode,
                  controller: _controller,
                  style: TextStyle(fontFamily: 'monospace', fontSize: 12.5, height: 1.2, color: scheme.onSurface),
                  decoration: InputDecoration(
                    isDense: true,
                    contentPadding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
                    filled: true,
                    fillColor: scheme.surfaceContainerLowest,
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(4),
                      borderSide: BorderSide(color: scheme.primary.withValues(alpha: 0.55)),
                    ),
                  ),
                  onSubmitted: (value) {
                    // IME 组合输入里的回车是确认候选词，不是提交
                    if (_controller.value.composing.isValid) return;
                    _submit(fromBlur: false);
                  },
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
