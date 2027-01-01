import 'package:material_ui/material_ui.dart';

import 'copy_button.dart';
import 'highlight_lang.dart';

// 未闭合围栏每个 delta 都重建，重设更低的同步高亮上限
const int _openFenceCharLimit = 4000;

class CodeBlock extends StatelessWidget {
  const CodeBlock(this.code, {this.language, this.closed = true, super.key});

  final String code;
  final String? language;
  final bool closed;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final lang = resolveLanguage(language);
    final limit = closed ? highlightCharLimit : _openFenceCharLimit;
    final span = lang != null && code.length <= limit
        ? highlightCode(code, lang, brightness: theme.brightness)
        : TextSpan(text: code);
    final label = language == null || language!.trim().isEmpty ? 'text' : language!.trim().toLowerCase();
    return Container(
      margin: const EdgeInsets.symmetric(vertical: 6),
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(color: scheme.surfaceContainerLowest, borderRadius: BorderRadius.circular(10)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Container(
            padding: const EdgeInsets.fromLTRB(12, 2, 4, 2),
            decoration: BoxDecoration(
              color: scheme.surfaceContainerLow,
              border: Border(bottom: BorderSide(color: scheme.outlineVariant)),
            ),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    label,
                    style: TextStyle(fontSize: 11, color: scheme.onSurfaceVariant, fontFamily: 'monospace'),
                  ),
                ),
                CopyButton(code),
              ],
            ),
          ),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.fromLTRB(12, 10, 12, 12),
            child: Text.rich(
              span,
              style: TextStyle(fontFamily: 'monospace', fontSize: 12.5, height: 1.45, color: scheme.onSurface),
            ),
          ),
        ],
      ),
    );
  }
}
