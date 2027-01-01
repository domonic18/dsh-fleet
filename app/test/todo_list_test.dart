import 'package:flutter_test/flutter_test.dart';

import 'package:fleet/state/todo_list.dart';

void main() {
  group('parseTodos', () {
    test('解析 todos 数组的 content/status', () {
      final todos = parseTodos(
        '{"todos":[{"content":"读代码","status":"completed"},{"content":"改测试","status":"in_progress"},{"content":"跑 lint","status":"pending"}]}',
      );
      expect(todos?.map((item) => '${item.status}:${item.content}'), [
        'completed:读代码',
        'in_progress:改测试',
        'pending:跑 lint',
      ]);
    });

    test('流式半截 JSON、空输入、非对象、空数组、字段缺失都返回 null', () {
      expect(parseTodos(null), isNull);
      expect(parseTodos(''), isNull);
      expect(parseTodos('{"todos":[{"content":"a"'), isNull);
      expect(parseTodos('[1,2]'), isNull);
      expect(parseTodos('{"todos":[]}'), isNull);
      expect(parseTodos('{"todos":[{"content":"a"}]}'), isNull);
      expect(parseTodos('{"todos":["a"]}'), isNull);
      expect(parseTodos('{"command":"ls"}'), isNull);
    });
  });
}
