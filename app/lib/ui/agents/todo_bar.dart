import 'package:material_ui/material_ui.dart';

import '../../state/todo_list.dart';
import '../theme/status_colors.dart';

/// 输入框上方的 TODO 条（仿 dsh-Go 的 dock todo bar）：细条「3/7 · 正在：x」+ 进度线 + chevron，
/// 点一下原地展开整张清单（完成项淡化、进行中加粗），清单最多占屏高 30%（上限 196）内滚。
/// 只在最后一个回合有 TodoWrite 时出现——新回合开始即收起，避免挂着上一轮的旧清单。
class TodoBar extends StatefulWidget {
  const TodoBar(this.todos, {required this.running, super.key});

  final List<TodoItem> todos;
  final bool running;

  static const maxListShare = 0.3;
  static const maxListHeight = 196.0;

  @override
  State<TodoBar> createState() => _TodoBarState();
}

class _TodoBarState extends State<TodoBar> {
  bool _open = false;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final colors = AppStatusColors.of(context);
    final todos = widget.todos;
    final done = todos.where((todo) => todo.status == 'completed').length;
    final current =
        todos.where((todo) => todo.status == 'in_progress').firstOrNull ??
        todos.where((todo) => todo.status != 'completed').firstOrNull;
    final label = current == null
        ? '全部完成'
        : widget.running && current.status == 'in_progress'
        ? '正在：${current.content}'
        : '下一步：${current.content}';
    final maxList = (MediaQuery.sizeOf(context).height * TodoBar.maxListShare).clamp(0.0, TodoBar.maxListHeight);
    return Container(
      margin: const EdgeInsets.fromLTRB(16, 6, 16, 0),
      decoration: BoxDecoration(
        color: scheme.surfaceContainerLow,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: scheme.outlineVariant),
      ),
      clipBehavior: Clip.antiAlias,
      child: Material(
        type: MaterialType.transparency,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Semantics(
              button: true,
              expanded: _open,
              label: '任务进度 $done/${todos.length} · $label',
              excludeSemantics: true,
              child: InkWell(
                onTap: () => setState(() => _open = !_open),
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(12, 8, 8, 8),
                  child: Row(
                    children: [
                      Icon(Icons.checklist_rounded, size: 16, color: scheme.onSurfaceVariant),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text.rich(
                          TextSpan(
                            children: [
                              TextSpan(
                                text: '$done/${todos.length}',
                                style: theme.textTheme.bodySmall?.copyWith(fontSize: 13, fontWeight: FontWeight.w600),
                              ),
                              TextSpan(
                                text: ' · $label',
                                style: theme.textTheme.bodySmall?.copyWith(
                                  fontSize: 13,
                                  color: scheme.onSurfaceVariant,
                                ),
                              ),
                            ],
                          ),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                      const SizedBox(width: 8),
                      SizedBox(
                        width: 48,
                        child: ClipRRect(
                          borderRadius: BorderRadius.circular(3),
                          child: LinearProgressIndicator(
                            value: todos.isEmpty ? 0 : done / todos.length,
                            minHeight: 3,
                            backgroundColor: scheme.surfaceContainerHighest,
                            color: colors.running,
                          ),
                        ),
                      ),
                      const SizedBox(width: 6),
                      AnimatedRotation(
                        turns: _open ? 0.5 : 0,
                        duration: const Duration(milliseconds: 150),
                        child: Icon(Icons.expand_more_rounded, size: 18, color: scheme.onSurfaceVariant),
                      ),
                    ],
                  ),
                ),
              ),
            ),
            if (_open)
              ConstrainedBox(
                constraints: BoxConstraints(maxHeight: maxList),
                child: SingleChildScrollView(
                  padding: const EdgeInsets.fromLTRB(12, 0, 12, 10),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [for (final todo in todos) _TodoRow(todo)],
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _TodoRow extends StatelessWidget {
  const _TodoRow(this.todo);

  final TodoItem todo;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final colors = AppStatusColors.of(context);
    final (icon, color) = switch (todo.status) {
      'completed' => (Icons.check_circle_rounded, colors.ok),
      'in_progress' => (Icons.radio_button_checked_rounded, colors.running),
      _ => (Icons.radio_button_unchecked_rounded, colors.muted),
    };
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.only(top: 2),
            child: Icon(icon, size: 16, color: color),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              todo.content,
              style: theme.textTheme.bodySmall?.copyWith(
                fontSize: 13,
                color: todo.status == 'completed' ? scheme.onSurfaceVariant : scheme.onSurface,
                fontWeight: todo.status == 'in_progress' ? FontWeight.w600 : null,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
