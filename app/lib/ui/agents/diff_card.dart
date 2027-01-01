import 'package:material_ui/material_ui.dart';

import '../../state/diff_lines.dart';
import '../../state/timeline.dart';
import '../common/copy_button.dart';
import '../theme/status_colors.dart';

/// 放大查看单个改动（改动 tab 与文件树共用）
Future<void> showDiffDialog(BuildContext context, DiffInfo diff) => showDialog<void>(
  context: context,
  builder: (context) => AlertDialog(
    title: Text(diff.path, style: const TextStyle(fontFamily: 'monospace', fontSize: 14)),
    content: SizedBox(width: 640, child: SingleChildScrollView(child: DiffCard(diff, initiallyExpanded: true))),
    actions: [TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('关闭'))],
  ),
);

class DiffCard extends StatefulWidget {
  const DiffCard(this.diff, {this.initiallyExpanded = false, super.key});

  final DiffInfo diff;
  final bool initiallyExpanded;

  @override
  State<DiffCard> createState() => _DiffCardState();
}

class _DiffCardState extends State<DiffCard> {
  late DiffResult _result;

  @override
  void initState() {
    super.initState();
    _result = computeDiff(widget.diff.oldText, widget.diff.newText);
  }

  @override
  void didUpdateWidget(DiffCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.diff.oldText != widget.diff.oldText || oldWidget.diff.newText != widget.diff.newText) {
      _result = computeDiff(widget.diff.oldText, widget.diff.newText);
    }
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final removeColor = scheme.error;
    final addColor = AppStatusColors.of(context).ok;
    return Card(
      margin: const EdgeInsets.symmetric(vertical: 4),
      child: ExpansionTile(
        initiallyExpanded: widget.initiallyExpanded,
        leading: const Icon(Icons.difference_outlined, size: 18),
        title: Row(
          children: [
            Expanded(
              child: Text(
                widget.diff.path,
                style: const TextStyle(fontSize: 13, fontFamily: 'monospace'),
                overflow: TextOverflow.ellipsis,
              ),
            ),
            Text(
              '+${_result.added}',
              style: TextStyle(fontSize: 12, color: addColor, fontFamily: 'monospace'),
            ),
            const SizedBox(width: 6),
            Text(
              '−${_result.removed}',
              style: TextStyle(fontSize: 12, color: removeColor, fontFamily: 'monospace'),
            ),
            const SizedBox(width: 4),
            CopyButton(toUnifiedPatch(widget.diff.path, _result), tooltip: '复制补丁'),
          ],
        ),
        dense: true,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(8, 0, 8, 8),
            child: Container(
              clipBehavior: Clip.antiAlias,
              padding: const EdgeInsets.symmetric(vertical: 6),
              decoration: BoxDecoration(color: scheme.surfaceContainerLowest, borderRadius: BorderRadius.circular(8)),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  for (final line in _result.lines)
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 1),
                      color: switch (line.op) {
                        DiffOp.delete => removeColor.withValues(alpha: 0.12),
                        DiffOp.insert => addColor.withValues(alpha: 0.12),
                        DiffOp.equal => null,
                      },
                      child: Row(
                        children: [
                          SizedBox(
                            width: 32,
                            child: Text(
                              line.op == DiffOp.insert ? '' : '${line.oldNo ?? ''}',
                              style: TextStyle(fontSize: 11, color: scheme.onSurfaceVariant, fontFamily: 'monospace'),
                              textAlign: TextAlign.right,
                            ),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              '${switch (line.op) {
                                DiffOp.delete => '-',
                                DiffOp.insert => '+',
                                DiffOp.equal => ' ',
                              }}${line.text}',
                              style: TextStyle(fontFamily: 'monospace', fontSize: 12, color: scheme.onSurface),
                            ),
                          ),
                        ],
                      ),
                    ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
