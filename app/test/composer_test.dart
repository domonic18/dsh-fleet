import 'package:flutter/services.dart' show LogicalKeyboardKey;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:fleet/client/dto.dart';
import 'package:fleet/ui/agents/composer_area.dart';
import 'package:fleet/ui/common/composer.dart';

void main() {
  Future<TextEditingController> pumpComposer(
    WidgetTester tester, {
    required bool running,
    required VoidCallback onSend,
    bool enterSends = true,
  }) async {
    final controller = TextEditingController();
    addTearDown(controller.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: PromptComposer(controller: controller, running: running, enterSends: enterSends, onSend: onSend, onCancel: () {}),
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

  testWidgets('回合运行中：输入框仍可输入，Enter 照常发送（服务端排队），停止与发送按钮并存', (tester) async {
    var sent = 0;
    final controller = await pumpComposer(tester, running: true, onSend: () => sent++);
    expect(tester.widget<TextField>(find.byType(TextField)).enabled, isNot(isFalse));
    expect(find.text('回合运行中，发送将排队'), findsOneWidget);
    await tester.enterText(find.byType(TextField), '下一条');
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pump();
    expect(sent, 1);
    expect(controller.text, '下一条');
    expect(find.byIcon(Icons.stop_rounded), findsOneWidget);
    expect(find.byIcon(Icons.arrow_upward_rounded), findsOneWidget);
  });

  testWidgets('queueOnRunning=false（DSH 原生会话）：运行中只能取消，Enter 不发送且无发送按钮', (tester) async {
    var sent = 0;
    final controller = TextEditingController();
    addTearDown(controller.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: PromptComposer(
            controller: controller,
            running: true,
            queueOnRunning: false,
            onSend: () => sent++,
            onCancel: () {},
          ),
        ),
      ),
    );
    await tester.tap(find.byType(TextField));
    await tester.pump();
    expect(find.text('回合运行中…'), findsOneWidget);
    await tester.enterText(find.byType(TextField), '下一条');
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pump();
    expect(sent, 0);
    expect(find.byIcon(Icons.stop_rounded), findsOneWidget);
    expect(find.byIcon(Icons.arrow_upward_rounded), findsNothing);
  });

  testWidgets('enterSends=false：Enter 不发送，Ctrl+Enter 与 ⌘+Enter 发送', (tester) async {
    var sent = 0;
    await pumpComposer(tester, running: false, enterSends: false, onSend: () => sent++);
    await tester.enterText(find.byType(TextField), '换行');
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pump();
    expect(sent, 0);

    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await tester.pump();
    expect(sent, 1);

    await tester.sendKeyDownEvent(LogicalKeyboardKey.metaLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.metaLeft);
    await tester.pump();
    expect(sent, 2);
  });

  testWidgets('IME 组合输入中 Enter 不发送（上屏确认），组合结束后恢复', (tester) async {
    var sent = 0;
    final controller = await pumpComposer(tester, running: false, onSend: () => sent++);
    controller.value = const TextEditingValue(
      text: 'ni',
      selection: TextSelection.collapsed(offset: 2),
      composing: TextRange(start: 0, end: 2),
    );
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pump();
    expect(sent, 0, reason: '组合区激活时 Enter 归 IME');

    controller.value = const TextEditingValue(text: '你', selection: TextSelection.collapsed(offset: 1));
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pump();
    expect(sent, 1);
  });

  testWidgets('待发排队 chip：显示条数，点「撤回」回调', (tester) async {
    var withdrawn = 0;
    final controller = TextEditingController();
    addTearDown(controller.dispose);
    const conversation = ConversationRecord(
      id: 'c',
      workspaceId: 'w',
      agentId: 'claude-code',
      kind: 'claude-code',
      title: '',
      createdAt: '',
      updatedAt: '',
      status: 'running',
      queuedCount: 2,
    );
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ComposerArea(
            controller: controller,
            conversation: conversation,
            agent: null,
            running: true,
            pending: const [],
            uploading: false,
            enterSends: true,
            onSend: () {},
            onCancel: () {},
            onModel: (_, _) {},
            onMode: (_, _) {},
            onRemovePending: (_) {},
            onAttach: null,
            onWithdrawQueue: () => withdrawn++,
          ),
        ),
      ),
    );
    expect(find.text('排队 2 条'), findsOneWidget);
    await tester.tap(find.text('撤回'));
    await tester.pump();
    expect(withdrawn, 1);
  });
}
