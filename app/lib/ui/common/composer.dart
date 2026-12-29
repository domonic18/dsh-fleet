import 'package:flutter/services.dart' show LogicalKeyboardKey;
import 'package:material_ui/material_ui.dart';

class PromptComposer extends StatelessWidget {
  const PromptComposer({
    required this.controller,
    required this.running,
    required this.onSend,
    required this.onCancel,
    this.enterSends = true,
    this.queueOnRunning = true,
    this.onAttach,
    this.leading,
    this.trailing,
    this.hint = '输入消息，Shift+Enter 换行',
    super.key,
  });

  final TextEditingController controller;
  final bool running;
  final VoidCallback onSend;
  final VoidCallback onCancel;
  // false 时 Enter 换行，Ctrl/⌘+Enter 发送
  final bool enterSends;
  // 运行中能否继续发：默认排队，回合收尾自动续跑；false 时运行中只显停止按钮
  final bool queueOnRunning;

  // 为空即不显示附件按钮（codex 不支持附件）
  final VoidCallback? onAttach;
  // 底行左侧附加控件（如权限模式按钮），贴附件按钮右
  final Widget? leading;
  // 底行右侧附加控件（如模型思考深度胶囊），贴发送按钮左
  final Widget? trailing;
  final String hint;

  void _submit() {
    // IME 组合输入（候选浮窗）中的 Enter 是上屏确认，不能当发送
    if (controller.value.composing.isValid) return;
    if (running && !queueOnRunning) return;
    onSend();
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final compactButton = IconButton.styleFrom(
      minimumSize: const Size(32, 32),
      maximumSize: const Size(32, 32),
      padding: EdgeInsets.zero,
      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
    );
    return Container(
      margin: const EdgeInsets.fromLTRB(16, 4, 16, 12),
      padding: const EdgeInsets.fromLTRB(10, 8, 10, 8),
      decoration: BoxDecoration(color: scheme.surfaceContainer, borderRadius: BorderRadius.circular(16)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          CallbackShortcuts(
            // Web 多行 TextField 不触发 onSubmitted，用快捷键区分 Enter 发送 / Shift+Enter 换行（shift:false 才不吞换行）；
            // queueOnRunning 时运行中 Enter 照常发送：服务端入队，回合收尾自动续跑
            bindings: {
              if (enterSends) const SingleActivator(LogicalKeyboardKey.enter, shift: false): _submit,
              const SingleActivator(LogicalKeyboardKey.enter, control: true): _submit,
              const SingleActivator(LogicalKeyboardKey.enter, meta: true): _submit,
            },
            child: TextField(
              controller: controller,
              minLines: 1,
              maxLines: 6,
              style: TextStyle(fontSize: 14, height: 1.5, color: scheme.onSurface),
              decoration: InputDecoration(
                hintText: running ? (queueOnRunning ? '回合运行中，发送将排队' : '回合运行中…') : hint,
                hintStyle: TextStyle(color: scheme.onSurfaceVariant.withValues(alpha: 0.75)),
                isDense: true,
                filled: false,
                border: InputBorder.none,
                contentPadding: const EdgeInsets.fromLTRB(6, 6, 6, 2),
              ),
            ),
          ),
          Row(
            children: [
              if (onAttach != null)
                IconButton(
                  tooltip: '添加附件',
                  icon: const Icon(Icons.add_rounded, size: 20),
                  color: scheme.onSurfaceVariant,
                  style: compactButton,
                  onPressed: onAttach,
                ),
              if (leading != null) ...[
                SizedBox(width: onAttach != null ? 2 : 0),
                Flexible(child: leading!),
              ],
              Expanded(
                child: Align(
                  alignment: Alignment.centerRight,
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [if (trailing != null) Flexible(child: trailing!)],
                  ),
                ),
              ),
              const SizedBox(width: 6),
              if (running) ...[
                IconButton.filledTonal(
                  tooltip: '取消',
                  icon: const Icon(Icons.stop_rounded, size: 16),
                  style: compactButton,
                  onPressed: onCancel,
                ),
                if (queueOnRunning) const SizedBox(width: 4),
              ],
              if (!running || queueOnRunning)
                IconButton.filled(
                  tooltip: running ? '发送（排队）' : enterSends ? '发送（Enter）' : '发送（Ctrl/⌘+Enter）',
                  icon: const Icon(Icons.arrow_upward_rounded, size: 17),
                  style: compactButton,
                  onPressed: _submit,
                ),
            ],
          ),
        ],
      ),
    );
  }
}
