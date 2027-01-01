// 时间线自动跟底：懒构建列表的滚动范围是估值，打开长对话时跳一次到不了真正的底部；
// 用户往上翻之后新内容不能把视图抢回底部
import 'package:fleet/state/timeline.dart';
import 'package:fleet/ui/agents/tool_cards.dart';
import 'package:fleet/ui/common/timeline_list.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

// 前 400 行矮、其余行高：列表按已构建的行估范围，估值与真实范围相差很大
List<Widget> _rows(int count) => [
  for (var index = 0; index < count; index++) SizedBox(height: index < 400 ? 20 : 200, child: Text('row $index')),
];

Widget _host(List<Widget> rows, {int snap = 0}) => MaterialApp(
  home: Scaffold(
    body: Center(
      child: SizedBox(
        width: 400,
        height: 400,
        child: TimelineList(rows: rows, empty: const Text('空时间线'), snap: snap),
      ),
    ),
  ),
);

ScrollPosition _position(WidgetTester tester) => tester.state<ScrollableState>(find.byType(Scrollable)).position;

Matcher _atBottom(ScrollPosition position) => isCloseTo(position.maxScrollExtent, 1);

Matcher isCloseTo(double value, double epsilon) =>
    predicate<double>((pixels) => (pixels - value).abs() <= epsilon, '接近 $value');

void main() {
  testWidgets('打开长对话：连续几帧核对后停在真正的底部，最后一行在视口内', (tester) async {
    await tester.pumpWidget(_host(_rows(500)));
    await tester.pumpAndSettle();
    final position = _position(tester);
    expect(position.maxScrollExtent, isCloseTo(400 * 20 + 100 * 200 + 16 - 400, 1));
    expect(position.pixels, _atBottom(position));
    // 最后一行完整落在视口里（列表上下各 8 的内边距之内）
    final viewport = tester.getRect(find.byType(ListView));
    expect(tester.getRect(find.text('row 499')).bottom, lessThanOrEqualTo(viewport.bottom - 8));
  });

  testWidgets('在底部时内容变长继续跟底', (tester) async {
    await tester.pumpWidget(_host(_rows(500)));
    await tester.pumpAndSettle();
    await tester.pumpWidget(_host(_rows(650)));
    await tester.pumpAndSettle();
    final position = _position(tester);
    expect(position.pixels, _atBottom(position));
    expect(find.text('row 649'), findsOneWidget);
  });

  testWidgets('往上翻之后新内容不抢滚动；回到底部恢复跟随', (tester) async {
    await tester.pumpWidget(_host(_rows(500)));
    await tester.pumpAndSettle();
    final position = _position(tester);
    await tester.drag(find.byType(ListView), const Offset(0, 600));
    await tester.pumpAndSettle();
    final reading = position.pixels;
    expect(position.maxScrollExtent - reading, greaterThan(80));

    await tester.pumpWidget(_host(_rows(650)));
    await tester.pumpAndSettle();
    expect(position.pixels, isCloseTo(reading, 1));
    expect(find.text('row 649'), findsNothing);

    position.jumpTo(position.maxScrollExtent);
    await tester.pumpAndSettle();
    await tester.pumpWidget(_host(_rows(800)));
    await tester.pumpAndSettle();
    expect(position.pixels, _atBottom(position));
  });

  testWidgets('发出新消息（snap 变化）后无论翻到哪里都贴底', (tester) async {
    await tester.pumpWidget(_host(_rows(500)));
    await tester.pumpAndSettle();
    await tester.drag(find.byType(ListView), const Offset(0, 600));
    await tester.pumpAndSettle();
    await tester.pumpWidget(_host(_rows(501), snap: 1));
    await tester.pumpAndSettle();
    final position = _position(tester);
    expect(position.pixels, _atBottom(position));
  });

  testWidgets('没有行时显示空态', (tester) async {
    await tester.pumpWidget(_host([]));
    expect(find.text('空时间线'), findsOneWidget);
    expect(find.byType(Scrollable), findsNothing);
  });

  testWidgets('工具卡标题与工具名相同时不重复显示', (tester) async {
    final timeline = Timeline();
    timeline.apply({'type': 'item-start', 'itemId': 't1', 'kind': 'tool', 'toolName': 'Bash', 'title': 'Bash'});
    timeline.apply({'type': 'item-start', 'itemId': 't2', 'kind': 'tool', 'toolName': 'Read', 'title': '/w/a.ts'});
    final items = timeline.items.values.toList();
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(body: Column(children: [ToolCard(items[0]), ToolCard(items[1])])),
      ),
    );
    expect(find.text('Bash'), findsOneWidget);
    expect(find.text('Bash：Bash'), findsNothing);
    expect(find.text('Read：/w/a.ts'), findsOneWidget);
  });
}
