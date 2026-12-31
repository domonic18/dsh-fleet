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

  testWidgets('发送/停止按钮紧凑 30px 圆形（对齐 Codex 原型）', (tester) async {
    await pumpComposer(tester, running: true, onSend: () {});
    final stop = find.ancestor(of: find.byIcon(Icons.stop_rounded), matching: find.byType(IconButton));
    final send = find.ancestor(of: find.byIcon(Icons.arrow_upward_rounded), matching: find.byType(IconButton));
    expect(tester.getSize(stop), const Size(30, 30));
    expect(tester.getSize(send), const Size(30, 30));
  });

  testWidgets('queueOnRunning=false（DSH 会话）：运行中只能取消，Enter 不发送且无发送按钮', (tester) async {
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

  testWidgets('trailing 控件渲染在输入框底行', (tester) async {
    final controller = TextEditingController();
    addTearDown(controller.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: PromptComposer(
            controller: controller,
            running: false,
            onSend: () {},
            onCancel: () {},
            trailing: const Text('深度'),
          ),
        ),
      ),
    );
    expect(find.text('深度'), findsOneWidget);
  });

  testWidgets('输入区思考深度胶囊：点按回传锚点，运行中禁用，无档位不显示', (tester) async {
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
      status: ConversationStatus.idle,
      effort: 'high',
    );
    const agent = CatalogItem(
      id: 'claude-code',
      kind: 'claude-code',
      label: 'Claude Code',
      available: true,
      permissionModes: ['default'],
      efforts: ['low', 'medium', 'high'],
    );
    Rect? anchor;
    CatalogItem? tapped;
    Widget host({required bool running, CatalogItem? item, ConversationRecord? record, void Function(CatalogItem, Rect)? onEffort}) =>
        MaterialApp(
          home: Scaffold(
            body: ComposerArea(
              controller: controller,
              conversation: record ?? conversation,
              agent: item ?? agent,
              running: running,
              pending: const [],
              uploading: false,
              enterSends: true,
              onSend: () {},
              onCancel: () {},
              onMode: (_, _) {},
              onRemovePending: (_) {},
              onAttach: null,
              onEffort: onEffort ?? (catalogItem, rect) {
                tapped = catalogItem;
                anchor = rect;
              },
            ),
          ),
        );

    await tester.pumpWidget(host(running: false));
    expect(find.text('高'), findsOneWidget);
    await tester.tap(find.text('高'));
    await tester.pump();
    expect(tapped, same(agent));
    expect(anchor, isNotNull);

    anchor = null;
    await tester.pumpWidget(host(running: true));
    await tester.tap(find.text('高'));
    await tester.pump();
    expect(anchor, isNull, reason: '运行中禁用');

    const acpConversation = ConversationRecord(
      id: 'c2',
      workspaceId: 'w',
      agentId: 'acp',
      kind: 'acp',
      title: '',
      createdAt: '',
      updatedAt: '',
      status: ConversationStatus.idle,
      effort: 'high',
    );
    await tester.pumpWidget(host(
      running: false,
      record: acpConversation,
      item: const CatalogItem(id: 'acp', kind: 'acp', label: 'ACP', available: true, permissionModes: []),
    ));
    expect(find.text('高'), findsNothing);
  });

  testWidgets('输入区权限胶囊：位于输入框底行附件按钮右，点按回传锚点，运行中禁用，无权限模式不显示', (tester) async {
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
      status: ConversationStatus.idle,
    );
    const agent = CatalogItem(
      id: 'claude-code',
      kind: 'claude-code',
      label: 'Claude Code',
      available: true,
      permissionModes: ['default', 'plan'],
    );
    Rect? anchor;
    Future<void> pump({required bool running, CatalogItem? item}) => tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: ComposerArea(
          controller: controller,
          conversation: conversation,
          agent: item ?? agent,
          running: running,
          pending: const [],
          uploading: false,
          enterSends: true,
          onSend: () {},
          onCancel: () {},
          onMode: (_, rect) => anchor = rect,
          onRemovePending: (_) {},
          onAttach: () {},
        ),
      ),
    ));

    await pump(running: false);
    expect(find.text('默认权限'), findsOneWidget);
    expect(tester.getTopLeft(find.text('默认权限')).dy, greaterThanOrEqualTo(tester.getBottomLeft(find.byType(TextField)).dy));
    expect(tester.getTopLeft(find.text('默认权限')).dx, greaterThan(tester.getTopRight(find.byIcon(Icons.add_rounded)).dx));
    await tester.tap(find.text('默认权限'));
    await tester.pump();
    expect(anchor, isNotNull);

    anchor = null;
    await pump(running: true);
    await tester.tap(find.text('默认权限'));
    await tester.pump();
    expect(anchor, isNull, reason: '运行中禁用');

    await pump(
      running: false,
      item: const CatalogItem(id: 'acp', kind: 'acp', label: 'ACP', available: true, permissionModes: []),
    );
    expect(find.text('默认权限'), findsNothing);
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
      status: ConversationStatus.running,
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
