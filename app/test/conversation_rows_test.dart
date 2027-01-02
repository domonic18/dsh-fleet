import 'package:fleet/client/dto.dart';
import 'package:fleet/client/sse.dart';
import 'package:fleet/state/conversation.dart';
import 'package:fleet/state/timeline.dart';
import 'package:fleet/ui/agents/agent_icons.dart';
import 'package:fleet/ui/agents/list/conversation_rows.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_svg/flutter_svg.dart';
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
  status: ConversationStatus.idle,
);

const _running = ConversationRecord(
  id: 'c2',
  workspaceId: 'w1',
  agentId: 'codex',
  kind: 'codex',
  title: '跑一个任务',
  createdAt: '2026-12-28T01:00:00.000Z',
  updatedAt: '2026-12-28T03:00:00.000Z',
  status: ConversationStatus.running,
);

// 覆盖 build() 不起 SSE：实时状态由测试直接给
class _LiveController extends ConversationController {
  _LiveController(super.conversationId);

  @override
  ConversationState? build() =>
      ConversationState(conversation: _running, timeline: Timeline(), sseStatus: SseStatus.online);
}

Widget _row(Widget child) => ProviderScope(
  child: MaterialApp(
    home: Scaffold(body: SizedBox(width: 264, height: 600, child: child)),
  ),
);

// 选中行会 watch conversationProvider：没 override 的用例不要选中
Widget _conversationRow(ConversationRecord conversation, {String? selectedId, String? agentLabel = 'Claude Code'}) =>
    ConversationRow(
      conversation: conversation,
      agentLabel: agentLabel,
      selected: conversation.id == selectedId,
      onTap: () {},
      onDeleted: (_) {},
    );

void main() {
  test('agentBrandAsset 按 id 前缀与 kind 映射品牌 SVG，未知回落通用图标', () {
    expect(agentBrandAsset('claude-code', 'claude-code'), 'assets/brands/claude.svg');
    expect(agentBrandAsset('my-agent', 'claude-code'), 'assets/brands/claude.svg');
    expect(agentBrandAsset('codex', 'codex'), 'assets/brands/openai.svg');
    expect(agentBrandAsset('acp-gemini', 'acp'), 'assets/brands/googlegemini.svg');
    expect(agentBrandAsset('acp-opencode', 'acp'), 'assets/brands/opencode.svg');
    expect(agentBrandAsset('dsh', 'dsh'), 'assets/brands/deepseek.svg');
    expect(agentBrandAsset('DeepSeek-Flash', 'unknown'), 'assets/brands/deepseek.svg');
    expect(agentBrandAsset('mine', 'acp'), isNull);
    expect(agentFallbackIcon('mine', 'acp'), Icons.extension_outlined);
    expect(agentFallbackIcon('workbuddy', 'workbuddy'), Icons.handyman_outlined);
    expect(agentFallbackIcon('other', 'unknown'), Icons.smart_toy_outlined);
  });

  testWidgets('对话行：品牌图标 + 标题 +「时间 · Agent」单行副标题；Agent 查不到只剩时间', (tester) async {
    await tester.pumpWidget(
      _row(Column(children: [_conversationRow(_conversation), _conversationRow(_running, agentLabel: null)])),
    );
    await tester.pump();
    expect(find.byType(SvgPicture), findsNWidgets(2));
    expect(find.text('修一个 bug'), findsOneWidget);
    expect(find.textContaining('Claude Code'), findsOneWidget);
    // 两个时间标签同格式（带不带 Agent 后缀），只断言存在
    expect(find.textContaining(RegExp(r'^(今天|昨天|\d{2}-\d{2}) \d{2}:\d{2}')), findsNWidgets(2));
    expect(find.textContaining('·'), findsOneWidget);
    expect(find.byTooltip('对话操作'), findsNWidgets(2));
  });

  testWidgets('未读行标题前有圆点；置顶行有 pin；选中行图标以实时状态为准', (tester) async {
    final semantics = tester.ensureSemantics();
    const unread = ConversationRecord(
      id: 'u1',
      workspaceId: 'w1',
      agentId: 'claude-code',
      kind: 'claude-code',
      title: '有新回复',
      createdAt: '2026-12-28T01:00:00.000Z',
      updatedAt: '2026-12-28T03:00:00.000Z',
      status: ConversationStatus.idle,
      lastSeenAt: '2026-12-28T02:00:00.000Z',
    );
    const pinned = ConversationRecord(
      id: 'p1',
      workspaceId: 'w1',
      agentId: 'claude-code',
      kind: 'claude-code',
      title: '置顶对话',
      createdAt: '2026-12-28T01:00:00.000Z',
      updatedAt: '2026-12-28T03:00:00.000Z',
      status: ConversationStatus.idle,
      pinned: true,
    );
    await tester.pumpWidget(
      ProviderScope(
        overrides: [conversationProvider.overrideWith2(_LiveController.new)],
        child: _row(
          Column(
            children: [
              _conversationRow(unread),
              _conversationRow(pinned),
              _conversationRow(_running, selectedId: 'c2'),
            ],
          ),
        ),
      ),
    );
    await tester.pump();
    // 标签并入整行的语义节点，按包含匹配
    expect(find.bySemanticsLabel(RegExp('未读')), findsOneWidget);
    expect(find.byIcon(Icons.push_pin), findsOneWidget);
    final icons = tester.widgetList<AgentIcon>(find.byType(AgentIcon)).toList();
    expect(icons.where((icon) => icon.running), hasLength(1));
    expect(find.descendant(of: find.byType(AgentIcon), matching: find.byType(FadeTransition)), findsOneWidget);
    semantics.dispose();
  });

  testWidgets('选中对话快照空闲、实时运行中 → 图标动效', (tester) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [conversationProvider.overrideWith2(_LiveController.new)],
        child: MaterialApp(
          home: Scaffold(
            body: SizedBox(width: 264, height: 600, child: _conversationRow(_conversation, selectedId: 'c1')),
          ),
        ),
      ),
    );
    await tester.pump();
    expect(tester.widget<AgentIcon>(find.byType(AgentIcon)).running, isTrue);
  });

  testWidgets('DSH 会话行：标题缺省回落短 id、副标题 DSH、菜单可重命名、归档先确认', (tester) async {
    String? tapped;
    await tester.pumpWidget(
      _row(
        Column(
          children: [
            DshSessionRow(
              session: const SessionSummary(sessionId: 'session-plain0000000'),
              selected: false,
              onTap: () => tapped = 'plain',
            ),
            DshSessionRow(
              session: const SessionSummary(sessionId: 'session-named000000', title: '引擎会话', pinned: true),
              selected: true,
              onTap: () => tapped = 'named',
            ),
          ],
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byType(SvgPicture), findsNWidgets(2));
    expect(find.text('引擎会话'), findsOneWidget);
    expect(find.text('plain0000000'), findsOneWidget);
    expect(find.text('DSH'), findsNWidgets(2));
    expect(find.byIcon(Icons.push_pin), findsOneWidget);
    await tester.tap(find.text('引擎会话'));
    expect(tapped, 'named');

    await tester.tap(find.byTooltip('会话操作').last);
    await tester.pumpAndSettle();
    expect(find.text('取消置顶'), findsOneWidget);
    await tester.tap(find.text('归档会话'));
    await tester.pumpAndSettle();
    expect(find.text('确定归档「引擎会话」？归档后可在提示条里撤销。'), findsOneWidget);
    await tester.tap(find.text('取消'));
    await tester.pumpAndSettle();
    expect(find.byType(AlertDialog), findsNothing);

    await tester.tap(find.byTooltip('会话操作').last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('重命名'));
    await tester.pumpAndSettle();
    expect(find.text('重命名会话'), findsOneWidget);
    await tester.tap(find.text('取消'));
    await tester.pumpAndSettle();
    expect(find.byType(AlertDialog), findsNothing);
  });
}
