import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:fleet/state/todo_list.dart';
import 'package:fleet/ui/agents/todo_bar.dart';

const _todos = [
  TodoItem(content: '读代码', status: 'completed'),
  TodoItem(content: '改测试', status: 'in_progress'),
  TodoItem(content: '跑测试', status: 'pending'),
];

Widget _app(List<TodoItem> todos, {required bool running}) => MaterialApp(
  home: Scaffold(
    body: Center(
      child: SizedBox(width: 720, child: TodoBar(todos, running: running)),
    ),
  ),
);

// 折叠态只有头部一行富文本
String _headerText(WidgetTester tester) => tester.widget<Text>(find.byType(Text)).textSpan!.toPlainText();

void main() {
  testWidgets('折叠态：计数 + 正在项，展开后原地列出整张清单', (tester) async {
    await tester.pumpWidget(_app(_todos, running: true));
    expect(_headerText(tester), '1/3 · 正在：改测试');
    expect(find.text('读代码'), findsNothing);

    await tester.tap(find.byType(InkWell));
    await tester.pump();
    expect(find.text('读代码'), findsOneWidget);
    expect(find.text('改测试'), findsOneWidget);
    expect(find.text('跑测试'), findsOneWidget);

    await tester.tap(find.byType(InkWell));
    await tester.pump();
    expect(find.text('读代码'), findsNothing);
  });

  testWidgets('非运行中显示下一步；全部完成显示全部完成', (tester) async {
    await tester.pumpWidget(_app(_todos, running: false));
    expect(_headerText(tester), '1/3 · 下一步：改测试');

    await tester.pumpWidget(_app(const [TodoItem(content: '读代码', status: 'completed')], running: true));
    expect(_headerText(tester), '1/1 · 全部完成');
  });

  testWidgets('没有进行中项时回落到第一个未完成项', (tester) async {
    await tester.pumpWidget(
      _app(const [
        TodoItem(content: '读代码', status: 'completed'),
        TodoItem(content: '跑测试', status: 'pending'),
      ], running: true),
    );
    expect(_headerText(tester), '1/2 · 下一步：跑测试');
  });
}
