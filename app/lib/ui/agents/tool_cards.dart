import 'package:material_ui/material_ui.dart';

import '../../state/timeline.dart';
import '../common/widgets.dart';
import 'diff_card.dart';

// 常见工具给专用图标，其余统一扳手
IconData toolIcon(String? toolName) => switch (toolName) {
  'Write' || 'Edit' || 'MultiEdit' || 'NotebookEdit' => Icons.edit_outlined,
  'Bash' || 'BashOutput' || 'KillShell' => Icons.terminal_outlined,
  'Read' => Icons.description_outlined,
  'Glob' || 'Grep' => Icons.search_outlined,
  'WebSearch' => Icons.travel_explore_outlined,
  'WebFetch' => Icons.language_outlined,
  _ => Icons.build_outlined,
};

class ReasoningCard extends StatelessWidget {
  const ReasoningCard(this.item, {super.key});

  final TimelineItem item;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Card(
      margin: const EdgeInsets.symmetric(vertical: 4),
      child: ExpansionTile(
        leading: Icon(Icons.psychology_alt_outlined, size: 18, color: theme.colorScheme.onSurfaceVariant),
        title: Text('推理过程', style: theme.textTheme.bodyMedium?.copyWith(fontSize: 13)),
        dense: true,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
            child: SelectableText(
              item.text ?? '',
              style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant),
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
    final theme = Theme.of(context);
    final labelStyle = theme.textTheme.labelSmall?.copyWith(color: theme.colorScheme.onSurfaceVariant);
    final codeStyle = theme.textTheme.bodySmall?.copyWith(fontFamily: 'monospace', color: theme.colorScheme.onSurface);
    // 标题是工具名本身（入参未到或取不到有辨识度的入参）时不重复显示成「Bash：Bash」
    final name = item.toolName ?? '工具';
    final detail = item.title ?? '';
    final title = detail.isEmpty || detail == name ? name : '$name：$detail';
    return Card(
      margin: const EdgeInsets.symmetric(vertical: 4),
      child: ExpansionTile(
        leading: Icon(toolIcon(item.toolName), size: 18, color: theme.colorScheme.onSurfaceVariant),
        title: Row(
          children: [
            Expanded(
              child: Text(
                title,
                style: theme.textTheme.bodyMedium?.copyWith(fontSize: 13),
                overflow: TextOverflow.ellipsis,
              ),
            ),
            const SizedBox(width: 6),
            StatusChip.item(item.status),
          ],
        ),
        dense: true,
        children: [
          if (item.diff case final diff?)
            DiffCard(diff)
          else if (item.input != null && item.input!.isNotEmpty)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('输入', style: labelStyle),
                  SelectableText(item.input!, style: codeStyle),
                ],
              ),
            ),
          if (item.output != null && item.output!.isNotEmpty)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('输出', style: labelStyle),
                  SelectableText(item.output!, style: codeStyle),
                ],
              ),
            ),
        ],
      ),
    );
  }
}
