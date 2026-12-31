import 'package:flutter/services.dart' show LogicalKeyboardKey;
import 'package:material_ui/material_ui.dart';

import '../../client/browser_text_focus.dart' show consumeFieldRefocus;
import '../../client/clipboard_files.dart';
import '../../client/file_picker.dart';
import 'field_focus.dart';
import 'widgets.dart';

/// 输入区外壳：与时间线同宽居中；[above] 是输入框上方的状态条（待发附件 / 排队），靠左排
class ComposerShell extends StatelessWidget {
  const ComposerShell({required this.child, this.above = const [], super.key});

  final Widget child;
  final List<Widget> above;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: readingWidth),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            for (final widget in above)
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 4, 16, 0),
                child: Align(alignment: Alignment.centerLeft, child: widget),
              ),
            child,
          ],
        ),
      ),
    );
  }
}

class PromptComposer extends StatelessWidget {
  const PromptComposer({
    required this.controller,
    required this.running,
    required this.onSend,
    required this.onCancel,
    this.enterSends = true,
    this.queueOnRunning = true,
    this.onAttach,
    this.onPasteFiles,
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
  // 输入框聚焦时粘贴剪贴板里的文件；为空则粘贴原样放行（DSH 会话、codex）
  final void Function(List<PickedFile> files)? onPasteFiles;
  // 输入框底行左侧附加控件（如权限模式胶囊），贴附件按钮右
  final Widget? leading;
  // 输入框底行右侧附加控件（如思考深度胶囊），贴发送按钮左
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
    final actionButton = IconButton.styleFrom(
      minimumSize: const Size(30, 30),
      maximumSize: const Size(30, 30),
      padding: EdgeInsets.zero,
      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
    );
    return Container(
      margin: const EdgeInsets.fromLTRB(12, 4, 12, 12),
      padding: const EdgeInsets.fromLTRB(6, 5, 6, 5),
      decoration: BoxDecoration(
        color: scheme.surfaceContainerLow,
        borderRadius: BorderRadius.circular(22),
        border: Border.all(color: scheme.outlineVariant),
      ),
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
            child: _ComposerField(
              controller: controller,
              onPasteFiles: onPasteFiles,
              style: TextStyle(fontSize: 14, height: 1.5, color: scheme.onSurface),
              decoration: InputDecoration(
                hintText: running ? (queueOnRunning ? '回合运行中，发送将排队' : '回合运行中…') : hint,
                hintStyle: TextStyle(color: scheme.onSurfaceVariant.withValues(alpha: 0.8)),
                isDense: true,
                filled: false,
                border: InputBorder.none,
                contentPadding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
              ),
            ),
          ),
          Row(
            children: [
              if (onAttach != null)
                IconButton(
                  tooltip: '添加附件',
                  icon: const Icon(Icons.add_rounded, size: 20),
                  style: IconButton.styleFrom(
                    shape: const CircleBorder(),
                    side: BorderSide(color: scheme.outlineVariant),
                    minimumSize: const Size(34, 34),
                    padding: EdgeInsets.zero,
                  ),
                  onPressed: onAttach,
                ),
              if (leading != null) ...[
                const SizedBox(width: 4),
                leading!,
              ],
              Expanded(
                child: Align(alignment: Alignment.centerRight, child: trailing ?? const SizedBox.shrink()),
              ),
              const SizedBox(width: 4),
              if (running) ...[
                IconButton.filledTonal(
                  tooltip: '取消',
                  icon: const Icon(Icons.stop_rounded, size: 16),
                  style: actionButton,
                  onPressed: onCancel,
                ),
                if (queueOnRunning) const SizedBox(width: 4),
              ],
              if (!running || queueOnRunning)
                IconButton.filled(
                  tooltip: running ? '发送（排队）' : enterSends ? '发送（Enter）' : '发送（Ctrl/⌘+Enter）',
                  icon: const Icon(Icons.arrow_upward_rounded, size: 16),
                  style: actionButton,
                  onPressed: _submit,
                ),
            ],
          ),
        ],
      ),
    );
  }
}

// 自持 FocusNode：点按后可能要重走一遍失焦 → 聚焦（见 field_focus.dart）
class _ComposerField extends StatefulWidget {
  const _ComposerField({required this.controller, required this.style, required this.decoration, this.onPasteFiles});

  final TextEditingController controller;
  final TextStyle style;
  final InputDecoration decoration;
  final void Function(List<PickedFile> files)? onPasteFiles;

  @override
  State<_ComposerField> createState() => _ComposerFieldState();
}

class _ComposerFieldState extends State<_ComposerField> {
  final _focus = FocusNode();
  void Function()? _stopPaste;

  @override
  void initState() {
    super.initState();
    _stopPaste = onClipboardPaste(
      canHandle: () => _focus.hasFocus && widget.onPasteFiles != null,
      onFiles: (files) {
        if (mounted) widget.onPasteFiles?.call(files);
      },
    );
  }

  @override
  void dispose() {
    _stopPaste?.call();
    _focus.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => TextField(
        controller: widget.controller,
        focusNode: _focus,
        minLines: 1,
        maxLines: 6,
        style: widget.style,
        decoration: widget.decoration,
        onTap: () {
          if (consumeFieldRefocus()) resyncFieldFocus(_focus);
        },
      );
}
