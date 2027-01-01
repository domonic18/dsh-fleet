import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:fleet/client/turn_usage.dart';
import 'package:fleet/ui/agents/cards.dart';
import 'package:fleet/ui/agents/turn_summary_card.dart';
import 'package:fleet/state/timeline.dart';
import 'package:fleet/state/turn_groups.dart';

Widget _host(Widget child) => MaterialApp(home: Scaffold(body: child));

void main() {
  group('Todo 进度卡', () {
    testWidgets('TodoWrite 渲染成进度清单，显示完成计数与逐项状态图标', (tester) async {
      final item = TimelineItem(itemId: 't1', kind: ItemKind.tool, status: ItemStatus.done)
        ..toolName = 'TodoWrite'
        ..input =
            '{"todos":[{"content":"读代码","status":"completed"},{"content":"改测试","status":"in_progress"},{"content":"跑 lint","status":"pending"}]}';
      await tester.pumpWidget(
        _host(
          TimelineCard(
            ItemEntry(item),
            conversationId: 'c1',
            onRespond: (_, _) => fail('Todo 卡不应回调'),
            conversationRunning: false,
          ),
        ),
      );
      expect(find.text('任务进度'), findsOneWidget);
      expect(find.text('1/3'), findsOneWidget);
      expect(find.text('读代码'), findsOneWidget);
      expect(find.text('改测试'), findsOneWidget);
      expect(find.text('跑 lint'), findsOneWidget);
      expect(find.byIcon(Icons.check_circle_rounded), findsOneWidget);
      expect(find.byIcon(Icons.radio_button_checked_rounded), findsOneWidget);
      expect(find.byIcon(Icons.radio_button_unchecked_rounded), findsOneWidget);
    });
  });

  group('回合摘要卡', () {
    testWidgets('折叠态只显示计数，展开还原过程条目', (tester) async {
      final entries = projectEvents([
        {'type': 'user-message', 'text': '修一下'},
        {'type': 'item-start', 'itemId': 't1', 'kind': 'tool', 'toolName': 'Bash', 'title': 'ls'},
        {
          'type': 'item-final',
          'itemId': 't1',
          'patch': {'status': 'done'},
        },
        {'type': 'item-start', 'itemId': 'a1', 'kind': 'assistant'},
        {
          'type': 'item-final',
          'itemId': 'a1',
          'patch': {'text': '好了'},
        },
        {'type': 'turn-end', 'status': 'ok'},
      ]).entries;
      final group = groupTurns(entries, conversationRunning: false).single;
      await tester.pumpWidget(
        _host(
          TurnSummaryCard(
            group,
            conversationId: 'c1',
            onRespond: (_, _) => fail('折叠条目不应回调'),
            conversationRunning: false,
          ),
        ),
      );
      expect(find.text('已完成 · 1 次工具调用 · 1 条消息'), findsOneWidget);
      expect(find.text('Bash：ls'), findsNothing);
      await tester.tap(find.text('已完成 · 1 次工具调用 · 1 条消息'));
      await tester.pumpAndSettle();
      expect(find.text('Bash：ls'), findsOneWidget);
    });
  });

  group('回合统计', () {
    testWidgets('助手脚注右侧显示时长 · 步 · tokens', (tester) async {
      final item = TimelineItem(itemId: 'a1', kind: ItemKind.assistant, status: ItemStatus.done)..text = '好了';
      await tester.pumpWidget(
        _host(
          TimelineCard(
            ItemEntry(item),
            conversationId: 'c1',
            onRespond: (_, _) => fail('统计脚注不应回调'),
            conversationRunning: false,
            usage: const TurnUsage(durationMs: 12000, inputTokens: 120, outputTokens: 30),
            toolCount: 2,
          ),
        ),
      );
      expect(find.text('12 秒 · 2 步 · 150 tokens'), findsOneWidget);
    });

    testWidgets('回合摘要卡 trailing 显示同款统计', (tester) async {
      final entries = projectEvents([
        {'type': 'user-message', 'text': '跑一下'},
        {'type': 'item-start', 'itemId': 't1', 'kind': 'tool', 'toolName': 'Bash'},
        {
          'type': 'item-final',
          'itemId': 't1',
          'patch': {'status': 'done'},
        },
        {'type': 'item-start', 'itemId': 'a1', 'kind': 'assistant'},
        {
          'type': 'item-final',
          'itemId': 'a1',
          'patch': {'text': '好了'},
        },
        {
          'type': 'turn-end',
          'status': 'ok',
          'usage': {'durationMs': 104000, 'inputTokens': 10000, 'outputTokens': 2300},
        },
      ]).entries;
      final group = groupTurns(entries, conversationRunning: false).single;
      await tester.pumpWidget(
        _host(
          TurnSummaryCard(
            group,
            conversationId: 'c1',
            onRespond: (_, _) => fail('折叠条目不应回调'),
            conversationRunning: false,
          ),
        ),
      );
      expect(find.text('已完成 · 1 次工具调用 · 1 条消息'), findsOneWidget);
      expect(find.text('1 分 44 秒 · 1 步 · 12.3k tokens'), findsOneWidget);
    });
  });
}
