// 事件流的终态（握手被拒、帧处理失败）只能靠重新建流恢复：视图给重试入口，点了重建连接
import 'package:fleet/ui/agents/conversation_view.dart';
import 'package:fleet/ui/dsh/session_view.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'sse_fixture.dart';

Future<void> _pumpView(WidgetTester tester, FakeSseFactory sse, Widget view) => tester.pumpWidget(
  ProviderScope(
    overrides: [sse.override],
    child: MaterialApp(home: Scaffold(body: view)),
  ),
);

void main() {
  for (final (label, view) in [
    ('外部对话', const ConversationView(conversationId: 'c1')),
    ('DSH 会话', const DshSessionView(sessionId: 's1')),
  ]) {
    testWidgets('$label：事件流进终态显示原因与重试，重试停旧流重建', (tester) async {
      final sse = FakeSseFactory();
      await _pumpView(tester, sse, view);
      final first = sse.connections.single;
      first.fail('SSE 握手失败（HTTP 500）');
      await tester.pump();
      expect(find.text('SSE 握手失败（HTTP 500）'), findsOneWidget);
      expect(find.text('重试'), findsOneWidget);

      await tester.tap(find.text('重试'));
      await tester.pump();
      expect(first.stops, 1);
      expect(sse.connections.length, 2);
      expect(sse.connections.last.starts, 1);
      expect(find.text('重试'), findsNothing);
    });
  }
}
