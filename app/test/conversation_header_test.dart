import 'package:fleet/client/dto.dart';
import 'package:fleet/ui/agents/conversation_header.dart';
import 'package:fleet/ui/common/panel_toggle.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

const _conversation = ConversationRecord(
  id: 'c1',
  workspaceId: 'w1',
  agentId: 'claude-code',
  kind: 'claude-code',
  title: '修一个 bug',
  createdAt: '2026-12-28T01:00:00.000Z',
  updatedAt: '2026-12-28T02:00:00.000Z',
  status: 'idle',
  resolvedModel: 'claude-opus-4-7',
);

const _agent = CatalogItem(
  id: 'claude-code',
  kind: 'claude-code',
  label: 'Claude Code',
  available: true,
  permissionModes: ['default', 'plan'],
  efforts: ['low', 'medium', 'high', 'xhigh', 'max'],
  defaultModel: 'sonnet',
  defaultPermissionMode: 'plan',
);

Future<void> _pump(WidgetTester tester, ConversationHeader header) async {
  await tester.pumpWidget(ProviderScope(child: MaterialApp(home: Scaffold(body: header))));
}

void main() {
  testWidgets('ConversationHeader：左 侧栏开合 + 对话列表（无回调隐藏）、右 详情面板；详情面板按钮回调切换', (tester) async {
    var toggled = false;
    await _pump(
      tester,
      ConversationHeader(conversation: _conversation, agent: _agent, onRename: () {}, onDetail: () {}, onDelete: () {}, onTogglePanel: () => toggled = true),
    );
    expect(find.byTooltip('对话列表'), findsNothing);
    expect(find.byTooltip('收起侧栏'), findsOneWidget);
    expect(find.byTooltip('对话详情面板'), findsOneWidget);
    // 左侧：侧栏开合（左）；右侧：详情面板（右）
    expect(tester.widgetList<PanelIcon>(find.byType(PanelIcon)).map((icon) => icon.side), [PanelSide.left, PanelSide.right]);
    await tester.tap(find.byTooltip('对话详情面板'));
    expect(toggled, isTrue);
  });

  testWidgets('ConversationHeader 对话列表按钮：回调存在时显示在标题左侧并可点按', (tester) async {
    var toggled = 0;
    await _pump(
      tester,
      ConversationHeader(
        conversation: _conversation,
        agent: _agent,
        onRename: () {},
        onDetail: () {},
        onDelete: () {},
        onTogglePanel: () {},
        onToggleConversations: () => toggled++,
      ),
    );
    expect(tester.widgetList<PanelIcon>(find.byType(PanelIcon)).map((icon) => icon.side), [PanelSide.left, PanelSide.left, PanelSide.right]);
    final toggleX = tester.getCenter(find.byTooltip('对话列表')).dx;
    expect(toggleX, lessThan(tester.getCenter(find.text('修一个 bug')).dx));
    await tester.tap(find.byTooltip('对话列表'));
    expect(toggled, 1);
  });

  testWidgets('ConversationHeader 模型胶囊：有回调时显示生效模型并回传锚点', (tester) async {
    Rect? modelAnchor;
    await _pump(
      tester,
      ConversationHeader(conversation: _conversation, agent: _agent, onRename: () {}, onDetail: () {}, onDelete: () {}, onTogglePanel: () {}, onModel: (anchor) => modelAnchor = anchor),
    );
    expect(find.text('claude-opus-4-7'), findsOneWidget);
    await tester.tap(find.text('claude-opus-4-7'));
    expect(modelAnchor, isNotNull);
  });

  testWidgets('ConversationHeader 副标题：内置条目类型与展示名同名时不重复拼', (tester) async {
    await _pump(
      tester,
      ConversationHeader(conversation: _conversation, agent: _agent, onRename: () {}, onDetail: () {}, onDelete: () {}, onTogglePanel: () {}),
    );
    expect(find.text('Claude Code'), findsOneWidget);
    expect(find.text('Claude Code · claude-code'), findsNothing);

    const customAgent = CatalogItem(id: 'mine', kind: 'acp', label: 'Mine', available: true, permissionModes: []);
    await _pump(
      tester,
      const ConversationHeader(
        conversation: ConversationRecord(
          id: 'c2',
          workspaceId: 'w1',
          agentId: 'mine',
          kind: 'acp',
          title: 't',
          createdAt: '',
          updatedAt: '',
          status: 'idle',
        ),
        agent: customAgent,
        onRename: _noop,
        onDetail: _noop,
        onDelete: _noop,
        onTogglePanel: _noop,
      ),
    );
    expect(find.text('Mine · acp'), findsOneWidget);
  });

  testWidgets('ConversationHeader 无 onModel 回调时不显示模型胶囊', (tester) async {
    await _pump(
      tester,
      ConversationHeader(conversation: _conversation, agent: _agent, onRename: () {}, onDetail: () {}, onDelete: () {}, onTogglePanel: () {}),
    );
    expect(find.text('claude-opus-4-7'), findsNothing);
  });
}

void _noop() {}
