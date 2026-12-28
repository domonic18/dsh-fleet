import 'package:flutter/services.dart' show LogicalKeyboardKey;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:fleet/ui/common/composer.dart';

void main() {
  Future<TextEditingController> pumpComposer(WidgetTester tester, {required bool running, required VoidCallback onSend}) async {
    final controller = TextEditingController();
    addTearDown(controller.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: PromptComposer(controller: controller, running: running, onSend: onSend, onCancel: () {}),
        ),
      ),
    );
    await tester.tap(find.byType(TextField));
    await tester.pump();
    return controller;
  }

  testWidgets('空闲：输入后 Enter 发送，Shift+Enter 不发送', (tester) async {
    var sent = 0;
    final controller = await pumpComposer(tester, running: false, onSend: () => sent++);
    await tester.enterText(find.byType(TextField), '你好');
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pump();
    expect(sent, 1);
    expect(controller.text, '你好');

    // 换行本身由引擎的文本输入层插入，测试环境模拟不了，只锁「Shift+Enter 不触发发送」
    await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
    await tester.pump();
    expect(sent, 1, reason: 'Shift+Enter 不发送');
  });

  testWidgets('回合运行中：输入框仍可输入，Enter 不发送，显示停止按钮', (tester) async {
    var sent = 0;
    final controller = await pumpComposer(tester, running: true, onSend: () => sent++);
    expect(tester.widget<TextField>(find.byType(TextField)).enabled, isNot(isFalse));
    await tester.enterText(find.byType(TextField), '下一条');
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pump();
    expect(sent, 0);
    expect(controller.text, '下一条');
    expect(find.byIcon(Icons.stop_rounded), findsOneWidget);
    expect(find.byIcon(Icons.arrow_upward_rounded), findsNothing);
  });
}
