import 'dart:convert';

class TodoItem {
  const TodoItem({required this.content, required this.status});

  final String content;
  final String status;
}

/// TodoWrite 的 input 形如 {"todos":[{"content":"…","status":"pending|in_progress|completed"}]}。
/// 流式中途或形状不符返回 null，调用方回落到普通工具卡。
List<TodoItem>? parseTodos(String? input) {
  if (input == null || input.isEmpty) return null;
  final Object? decoded;
  try {
    decoded = jsonDecode(input);
  } on FormatException {
    return null;
  }
  if (decoded is! Map<String, dynamic>) return null;
  final todos = decoded['todos'];
  if (todos is! List || todos.isEmpty) return null;
  final items = <TodoItem>[];
  for (final todo in todos) {
    if (todo is! Map<String, dynamic>) return null;
    final content = todo['content'];
    final status = todo['status'];
    if (content is! String || status is! String) return null;
    items.add(TodoItem(content: content, status: status));
  }
  return items;
}
