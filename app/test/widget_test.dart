import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:fleet/ui/agents/cards.dart';
import 'package:fleet/state/timeline.dart';

Widget _host(Widget child) => MaterialApp(home: Scaffold(body: child));

void main() {
  group('审批卡', () {
    testWidgets('pending 时点选项回调 optionId', (tester) async {
      String? seenRequestId;
      Map<String, dynamic>? seenDecision;
      final item = TimelineItem(itemId: 'approval-1', kind: 'approval', status: 'pending')
        ..requestId = 'approval-1'
        ..title = '执行命令'
        ..options = [
          {'id': 'allow', 'label': '允许'},
          {'id': 'reject', 'label': '拒绝'},
        ];
      await tester.pumpWidget(_host(TimelineCard(
        ItemEntry(item),
        onRespond: (requestId, decision) {
          seenRequestId = requestId;
          seenDecision = decision;
        },
        conversationRunning: true,
      )));

      await tester.tap(find.text('允许'));
      expect(seenRequestId, 'approval-1');
      expect(seenDecision, {'optionId': 'allow'});
    });

    testWidgets('resolved 后不渲染操作按钮，显示决定标签', (tester) async {
      final item = TimelineItem(itemId: 'approval-1', kind: 'approval', status: 'resolved')
        ..requestId = 'approval-1'
        ..title = '执行命令'
        ..decision = {'optionId': 'allow', 'label': '已允许'};
      await tester.pumpWidget(_host(TimelineCard(
        ItemEntry(item),
        onRespond: (_, _) => fail('resolved 后不应回调'),
        conversationRunning: false,
      )));

      expect(find.text('已允许'), findsOneWidget);
      expect(find.byType(FilledButton), findsNothing);
    });
  });

  group('提问卡', () {
    testWidgets('全部回答后才可提交，载荷带 answers 映射', (tester) async {
      String? seenRequestId;
      Map<String, dynamic>? seenDecision;
      final item = TimelineItem(itemId: 'question-1', kind: 'question', status: 'pending')
        ..requestId = 'question-1'
        ..questions = [
          {'id': 'q1', 'question': '改哪个文件？'},
          {'id': 'q2', 'question': '提交信息写什么？'},
        ];
      await tester.pumpWidget(_host(TimelineCard(
        ItemEntry(item),
        onRespond: (requestId, decision) {
          seenRequestId = requestId;
          seenDecision = decision;
        },
        conversationRunning: true,
      )));

      FilledButton submitButton() => tester.widget<FilledButton>(
        find.ancestor(of: find.text('提交回答'), matching: find.byType(FilledButton)),
      );
      expect(submitButton().onPressed, isNull);

      await tester.enterText(find.byType(TextField).at(0), 'a.dart');
      await tester.pump();
      expect(submitButton().onPressed, isNull);

      await tester.enterText(find.byType(TextField).at(1), 'fix: 修复空指针');
      await tester.pump();
      expect(submitButton().onPressed, isNotNull);

      await tester.tap(find.text('提交回答'));
      expect(seenRequestId, 'question-1');
      expect(seenDecision, {
        'answers': {'q1': 'a.dart', 'q2': 'fix: 修复空指针'},
      });
    });
  });
}
