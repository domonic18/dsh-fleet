import 'package:material_ui/material_ui.dart';

import '../../state/memory_entries.dart';
import '../common/fleet_dialog.dart';

/// 条目弹窗结果：delete 为真表示删除该条（此时 text 为空）
typedef MemoryEntryEdit = ({String text, bool delete});

Future<MemoryEntryEdit?> showMemoryEntryDialog(BuildContext context, {String initial = '', bool editing = false}) {
  return showDialog<MemoryEntryEdit>(
    context: context,
    builder: (_) => _EntryDialog(initial: initial, editing: editing),
  );
}

/// 原文弹窗：整份 AGENTS.md，返回新内容；null = 取消
Future<String?> showMemorySourceDialog(BuildContext context, {required String initial}) {
  return showDialog<String>(
    context: context,
    builder: (_) => _SourceDialog(initial: initial),
  );
}

// 控制器归对话框 State 所有：showDialog 返回时退场动画仍在重建 TextField
class _EntryDialog extends StatefulWidget {
  const _EntryDialog({required this.initial, required this.editing});

  final String initial;
  final bool editing;

  @override
  State<_EntryDialog> createState() => _EntryDialogState();
}

class _EntryDialogState extends State<_EntryDialog> {
  late final _controller = TextEditingController(text: widget.initial);
  String? _error;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _submit({bool delete = false}) {
    final text = _controller.text.trim();
    if (!delete && text.isEmpty) {
      setState(() => _error = '记忆内容不能为空');
      return;
    }
    Navigator.of(context).pop((text: delete ? '' : text, delete: delete));
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return FleetDialog(
      title: widget.editing ? '编辑记忆' : '添加记忆',
      actions: [
        if (widget.editing)
          OutlinedButton(
            key: const ValueKey('memory-entry-delete'),
            style: OutlinedButton.styleFrom(
              minimumSize: const Size.fromHeight(46),
              foregroundColor: scheme.error,
              side: BorderSide(color: scheme.outlineVariant),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
            ),
            onPressed: () => _submit(delete: true),
            child: const Text('删除'),
          ),
        const DialogCancelButton(),
        DialogPrimaryButton(label: widget.editing ? '保存' : '添加', onPressed: _submit),
      ],
      child: FieldBlock(
        label: '记忆内容',
        child: TextField(
          key: const ValueKey('memory-entry-field'),
          controller: _controller,
          autofocus: true,
          minLines: 2,
          maxLines: 6,
          maxLength: memoryEntryMaxLength,
          decoration: InputDecoration(hintText: '例如：这个项目的包管理器用 pnpm，不要用 npm', errorText: _error),
        ),
      ),
    );
  }
}

class _SourceDialog extends StatefulWidget {
  const _SourceDialog({required this.initial});

  final String initial;

  @override
  State<_SourceDialog> createState() => _SourceDialogState();
}

class _SourceDialogState extends State<_SourceDialog> {
  late final _controller = TextEditingController(text: widget.initial);

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return FleetDialog(
      title: '编辑原文 · AGENTS.md',
      maxWidth: 720,
      actions: [
        const DialogCancelButton(),
        DialogPrimaryButton(label: '保存', onPressed: () => Navigator.of(context).pop(_controller.text)),
      ],
      child: TextField(
        key: const ValueKey('memory-source-field'),
        controller: _controller,
        autofocus: true,
        minLines: 14,
        maxLines: 24,
        style: const TextStyle(fontFamily: 'monospace', fontSize: 12.5),
        decoration: const InputDecoration(hintText: '# 项目说明\n\n## 记忆\n\n- …'),
      ),
    );
  }
}
