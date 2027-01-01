import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:fleet/client/dto.dart';
import 'package:fleet/ui/agents/composer_area.dart';

void main() {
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
    Widget host({
      required bool running,
      CatalogItem? item,
      ConversationRecord? record,
      void Function(CatalogItem, Rect)? onEffort,
    }) => MaterialApp(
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
          onEffort:
              onEffort ??
              (catalogItem, rect) {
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
    await tester.pumpWidget(
      host(
        running: false,
        record: acpConversation,
        item: const CatalogItem(id: 'acp', kind: 'acp', label: 'ACP', available: true, permissionModes: []),
      ),
    );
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
    Future<void> pump({required bool running, CatalogItem? item}) => tester.pumpWidget(
      MaterialApp(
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
      ),
    );

    await pump(running: false);
    expect(find.text('默认权限'), findsOneWidget);
    expect(
      tester.getTopLeft(find.text('默认权限')).dy,
      greaterThanOrEqualTo(tester.getBottomLeft(find.byType(TextField)).dy),
    );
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
