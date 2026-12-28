import 'package:material_ui/material_ui.dart';

import '../../state/timeline.dart';
import '../common/widgets.dart';
import 'diff_card.dart';

class ReasoningCard extends StatelessWidget {
  const ReasoningCard(this.item, {super.key});

  final TimelineItem item;

  @override
  Widget build(BuildContext context) {
    return Card(
      margin: const EdgeInsets.symmetric(vertical: 4),
      child: ExpansionTile(
        title: const Text('推理过程', style: TextStyle(fontSize: 13)),
        dense: true,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
            child: SelectableText(
              item.text ?? '',
              style: TextStyle(fontSize: 13, color: Theme.of(context).colorScheme.outline),
            ),
          ),
        ],
      ),
    );
  }
}

class ToolCard extends StatelessWidget {
  const ToolCard(this.item, {super.key});

  final TimelineItem item;

  @override
  Widget build(BuildContext context) {
    final title = '${item.toolName ?? '工具'}：${item.title ?? ''}';
    return Card(
      margin: const EdgeInsets.symmetric(vertical: 4),
      child: ExpansionTile(
        leading: const Icon(Icons.build, size: 18),
        title: Row(
          children: [
            Expanded(child: Text(title, style: const TextStyle(fontSize: 13), overflow: TextOverflow.ellipsis)),
            StatusChip(item.status),
          ],
        ),
        dense: true,
        children: [
          if (item.diff case final diff?) DiffCard(diff) else if (item.input != null && item.input!.isNotEmpty)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text('输入', style: TextStyle(fontSize: 12, color: Colors.grey)),
                  SelectableText(
                    item.input!,
                    style: const TextStyle(fontFamily: 'monospace', fontSize: 12),
                  ),
                ],
              ),
            ),
          if (item.output != null && item.output!.isNotEmpty)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text('输出', style: TextStyle(fontSize: 12, color: Colors.grey)),
                  SelectableText(
                    item.output!,
                    style: const TextStyle(fontFamily: 'monospace', fontSize: 12),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}
