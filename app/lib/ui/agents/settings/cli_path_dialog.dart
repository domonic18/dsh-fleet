import 'package:material_ui/material_ui.dart';

import '../../common/fleet_dialog.dart';

/// 自定义 CLI 路径单字段弹窗；返回 null = 取消，其余 = 去空白后的命令名或绝对路径
Future<String?> showCliPathDialog(BuildContext context, {required String initial}) => showDialog<String>(
  context: context,
  builder: (_) => _CliPathDialog(initial: initial),
);

class _CliPathDialog extends StatefulWidget {
  const _CliPathDialog({required this.initial});

  final String initial;

  @override
  State<_CliPathDialog> createState() => _CliPathDialogState();
}

// 控制器归对话框 State：showDialog 返回时退场动画仍在重建 TextField，此刻 dispose 会触发断言
class _CliPathDialogState extends State<_CliPathDialog> {
  late final _controller = TextEditingController(text: widget.initial);

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _submit() {
    final value = _controller.text.trim();
    if (value.isEmpty) return;
    Navigator.of(context).pop(value);
  }

  @override
  Widget build(BuildContext context) {
    final saveable = _controller.text.trim().isNotEmpty;
    return FleetDialog(
      title: '自定义 CLI 路径',
      maxWidth: 440,
      actions: [
        const DialogCancelButton(),
        DialogPrimaryButton(label: '保存', onPressed: saveable ? _submit : null),
      ],
      child: FieldBlock(
        label: '可执行文件路径',
        child: TextField(
          controller: _controller,
          autofocus: true,
          decoration: const InputDecoration(
            hintText: 'claude 或 /opt/homebrew/bin/claude',
            helperText: 'PATH 上的命令名或绝对路径；填命令名即按 PATH 自动检测',
          ),
          onSubmitted: (_) => _submit(),
          onChanged: (_) => setState(() {}),
        ),
      ),
    );
  }
}
