import 'package:material_ui/material_ui.dart';

import 'code_lines.dart';

/// 只读代码视图：行号栏 + 软换行的代码行，逐行懒加载（超长行换行而不横向滚动）
class CodeView extends StatelessWidget {
  const CodeView({required this.code, this.language, super.key});

  final String code;
  final String? language;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final style = TextStyle(fontFamily: 'monospace', fontSize: 12.5, height: 1.5, color: scheme.onSurface);
    final lines = codeLines(code, language, brightness: theme.brightness);
    final digits = lines.length.toString().length;
    final gutterWidth = _measure('0' * digits, style) + 4;
    return SelectionArea(
      child: ListView.builder(
        padding: const EdgeInsets.symmetric(vertical: 10),
        itemCount: lines.length,
        itemBuilder: (context, index) => Padding(
          padding: const EdgeInsets.only(right: 16),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SizedBox(
                width: gutterWidth,
                child: Text(
                  '${index + 1}',
                  style: style.copyWith(color: scheme.outline),
                  textAlign: TextAlign.right,
                ),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Text.rich(
                  // 空行给一个空格占住行高
                  TextSpan(
                    children: lines[index].isEmpty
                        ? const [TextSpan(text: ' ')]
                        : [for (final span in lines[index]) TextSpan(text: span.text, style: span.style)],
                  ),
                  style: style,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

double _measure(String text, TextStyle style) {
  final painter = TextPainter(
    text: TextSpan(text: text, style: style),
    textDirection: TextDirection.ltr,
  )..layout();
  final width = painter.width;
  painter.dispose();
  return width;
}
