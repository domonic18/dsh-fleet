import 'package:flutter/services.dart' show LogicalKeyboardKey;
import 'package:material_ui/material_ui.dart';

class PromptComposer extends StatelessWidget {
  const PromptComposer({
    required this.controller,
    required this.running,
    required this.onSend,
    required this.onCancel,
    this.onAttach,
    this.hint = '输入消息，Enter 发送，Shift+Enter 换行',
    super.key,
  });

  final TextEditingController controller;
  final bool running;
  final VoidCallback onSend;
  final VoidCallback onCancel;

  // 为空即不显示附件按钮（codex 不支持附件）
  final VoidCallback? onAttach;
  final String hint;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.all(12),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          if (onAttach != null)
            Padding(
              padding: const EdgeInsets.only(right: 8),
              child: IconButton(tooltip: '添加附件', icon: const Icon(Icons.attach_file), onPressed: onAttach),
            ),
          Expanded(
            child: CallbackShortcuts(
              // Web 多行 TextField 不触发 onSubmitted，用快捷键区分 Enter 发送 / Shift+Enter 换行
              bindings: {const SingleActivator(LogicalKeyboardKey.enter): onSend},
              child: TextField(
                controller: controller,
                enabled: !running,
                minLines: 1,
                maxLines: 5,
                decoration: InputDecoration(
                  hintText: running ? '回合运行中…' : hint,
                  isDense: true,
                  border: const OutlineInputBorder(),
                ),
              ),
            ),
          ),
          const SizedBox(width: 8),
          if (running)
            OutlinedButton(onPressed: onCancel, child: const Text('取消'))
          else
            FilledButton(onPressed: onSend, child: const Text('发送')),
        ],
      ),
    );
  }
}
