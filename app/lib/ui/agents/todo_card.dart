import 'package:material_ui/material_ui.dart';

import '../../state/todo_list.dart';
import '../theme/status_colors.dart';

/// TodoWrite 渲染成进度清单：头部「任务进度 · done/total」+ 进度条 + 逐项状态图标
class TodoCard extends StatelessWidget {
  const TodoCard(this.todos, {super.key});

  final List<TodoItem> todos;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final colors = AppStatusColors.of(context);
    final done = todos.where((todo) => todo.status == 'completed').length;
    final next = todos.where((todo) => todo.status == 'in_progress').firstOrNull;
    return Card(
      margin: const EdgeInsets.symmetric(vertical: 4),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(Icons.checklist_rounded, size: 16, color: scheme.onSurfaceVariant),
                const SizedBox(width: 8),
                Text('任务进度', style: theme.textTheme.titleSmall?.copyWith(fontSize: 13)),
                const SizedBox(width: 8),
                Text(
                  '$done/${todos.length}',
                  style: theme.textTheme.labelSmall?.copyWith(color: scheme.onSurfaceVariant),
                ),
                const Spacer(),
                SizedBox(
                  width: 56,
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(3),
                    child: LinearProgressIndicator(
                      value: done / todos.length,
                      minHeight: 3,
                      backgroundColor: scheme.surfaceContainerHighest,
                      color: colors.running,
                    ),
                  ),
                ),
                const SizedBox(width: 6),
                Icon(Icons.expand_more_rounded, size: 16, color: scheme.onSurfaceVariant),
              ],
            ),
            if (next != null)
              Padding(
                padding: const EdgeInsets.only(top: 6),
                child: Text(
                  '下一步：${next.content}',
                  style: theme.textTheme.bodySmall?.copyWith(fontSize: 12, color: scheme.onSurfaceVariant),
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            const SizedBox(height: 10),
            for (final todo in todos)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 2),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Padding(
                      padding: const EdgeInsets.only(top: 2),
                      child: Icon(_iconFor(todo.status), size: 16, color: _colorFor(todo.status, colors)),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        todo.content,
                        style: theme.textTheme.bodySmall?.copyWith(
                          fontSize: 13,
                          color: todo.status == 'completed' ? scheme.onSurfaceVariant : scheme.onSurface,
                          decoration: todo.status == 'completed' ? TextDecoration.lineThrough : null,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }

  IconData _iconFor(String status) => switch (status) {
    'completed' => Icons.check_circle_rounded,
    'in_progress' => Icons.radio_button_checked_rounded,
    _ => Icons.radio_button_unchecked_rounded,
  };

  Color _colorFor(String status, AppStatusColors colors) => switch (status) {
    'completed' => colors.ok,
    'in_progress' => colors.running,
    _ => colors.muted,
  };
}
