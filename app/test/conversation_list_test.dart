import 'package:fleet/client/dto.dart';
import 'package:fleet/client/sse.dart';
import 'package:fleet/state/conversation.dart';
import 'package:fleet/state/timeline.dart';
import 'package:fleet/ui/agents/agent_icons.dart';
import 'package:fleet/ui/agents/conversation_list.dart';
import 'package:fleet/ui/agents/list_groups.dart';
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
  status: 'idle',
);

const _running = ConversationRecord(
  id: 'c2',
  workspaceId: 'w1',
  agentId: 'codex',
  kind: 'codex',
  title: '跑一个任务',
  createdAt: '2026-12-28T01:00:00.000Z',
  updatedAt: '2026-12-28T03:00:00.000Z',
  status: 'running',
);

// 覆盖 build() 不起 SSE：实时状态由测试直接给
class _LiveController extends ConversationController {
  _LiveController(super.conversationId);

  @override
  ConversationState? build() =>
      ConversationState(conversation: _running, timeline: Timeline(), sseStatus: SseStatus.online);
}

Future<void> _pumpList(
  WidgetTester tester, {
  required List<ConversationRecord> conversations,
  String? selectedId,
}) async {
  await tester.pumpWidget(
    ProviderScope(
      child: MaterialApp(
        home: Scaffold(
          body: SizedBox(
            width: 264,
            height: 600,
            child: ConversationList(
              conversations: conversations,
              selectedId: selectedId,
              onSelect: (_) {},
              onDeleted: (_) {},
            ),
          ),
        ),
      ),
    ),
  );
  // 运行中图标是无限往复动画，不能 pumpAndSettle
  await tester.pump();
}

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

  testWidgets('对话行与 DSH 会话同列展示：Agent 图标、工作目录、DSH 副标题，无原生会话分区', (tester) async {
    String? selectedSession;
    await tester.pumpWidget(ProviderScope(
      child: MaterialApp(
        home: Scaffold(
          body: SizedBox(
            width: 264,
            height: 600,
            child: ConversationList(
              conversations: const [_conversation],
              selectedId: null,
              onSelect: (_) {},
              onDeleted: (_) {},
              agentLabel: (_) => 'Claude Code',
              workspacePaths: const {'w1': '/Users/me/proj'},
              home: '/Users/me',
              dshSessions: const [SessionSummary(sessionId: 'session-abc123456789xyz', cwd: '/Users/me/native')],
              selectedSessionId: null,
              onSelectSession: (id) => selectedSession = id,
            ),
          ),
        ),
      ),
    ));
    await tester.pumpAndSettle();
    expect(find.byType(SvgPicture), findsNWidgets(2));
    expect(find.text('~/proj'), findsOneWidget);
    expect(find.text('原生会话'), findsNothing);
    expect(find.text('abc123456789'), findsOneWidget);
    expect(find.text('DSH'), findsOneWidget);
    expect(find.text('~/native'), findsOneWidget);

    await tester.tap(find.text('abc123456789'));
    expect(selectedSession, 'session-abc123456789xyz');
  });

  testWidgets('快照里运行中的对话行图标带呼吸动效，空闲行不动', (tester) async {
    final semantics = tester.ensureSemantics();
    await _pumpList(tester, conversations: const [_conversation, _running]);
    final icons = tester.widgetList<AgentIcon>(find.byType(AgentIcon)).toList();
    expect(icons, hasLength(2));
    expect(icons.where((icon) => icon.running), hasLength(1));
    // 动效只挂在运行中那一行
    expect(find.descendant(of: find.byType(AgentIcon), matching: find.byType(FadeTransition)), findsOneWidget);
    expect(find.bySemanticsLabel(RegExp('运行中')), findsOneWidget);
    semantics.dispose();
  });

  testWidgets('选中对话以实时状态为准：快照空闲、实时运行中 → 图标动效', (tester) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [conversationProvider.overrideWith2(_LiveController.new)],
        child: MaterialApp(
          home: Scaffold(
            body: SizedBox(
              width: 264,
              height: 600,
              child: ConversationList(
                conversations: const [_conversation],
                selectedId: 'c1',
                onSelect: (_) {},
                onDeleted: (_) {},
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    expect(tester.widget<AgentIcon>(find.byType(AgentIcon)).running, isTrue);
    expect(find.descendant(of: find.byType(AgentIcon), matching: find.byType(FadeTransition)), findsOneWidget);
  });

  testWidgets('未读对话行标题前有圆点；从未看过/运行中的行没有', (tester) async {
    final semantics = tester.ensureSemantics();
    const unread = ConversationRecord(
      id: 'u1',
      workspaceId: 'w1',
      agentId: 'claude-code',
      kind: 'claude-code',
      title: '有新回复',
      createdAt: '2026-12-28T01:00:00.000Z',
      updatedAt: '2026-12-28T03:00:00.000Z',
      status: 'idle',
      lastSeenAt: '2026-12-28T02:00:00.000Z',
    );
    await _pumpList(tester, conversations: const [_conversation, _running, unread]);
    // 标签并入整行的语义节点，按包含匹配
    expect(find.bySemanticsLabel(RegExp('未读')), findsOneWidget);
    expect(find.text('有新回复'), findsOneWidget);
    semantics.dispose();
  });

  testWidgets('DSH 会话并入同一列表：置顶排前、无置顶排尾；有标题显示标题；菜单可重命名、归档先确认', (tester) async {
    await tester.pumpWidget(ProviderScope(
      child: MaterialApp(
        home: Scaffold(
          body: SizedBox(
            width: 264,
            height: 600,
            child: ConversationList(
              conversations: const [_conversation],
              selectedId: null,
              onSelect: (_) {},
              onDeleted: (_) {},
              dshSessions: const [
                SessionSummary(sessionId: 'session-plain0000000'),
                SessionSummary(sessionId: 'session-named000000', title: '引擎会话', pinned: true),
              ],
              selectedSessionId: null,
            ),
          ),
        ),
      ),
    ));
    await tester.pumpAndSettle();
    expect(find.text('引擎会话'), findsOneWidget);
    expect(find.text('plain0000000'), findsOneWidget);
    expect(find.byIcon(Icons.push_pin), findsOneWidget);
    // 置顶 DSH 会话最前，未置顶 DSH 会话排尾
    expect(tester.getTopLeft(find.text('引擎会话')).dy, lessThan(tester.getTopLeft(find.text('修一个 bug')).dy));
    expect(tester.getTopLeft(find.text('修一个 bug')).dy, lessThan(tester.getTopLeft(find.text('plain0000000')).dy));

    // 归档先弹确认；取消不触发任何请求
    await tester.tap(find.byTooltip('会话操作').first);
    await tester.pumpAndSettle();
    expect(find.text('取消置顶'), findsOneWidget);
    await tester.tap(find.text('归档会话'));
    await tester.pumpAndSettle();
    expect(find.text('确定归档「引擎会话」？归档后可在提示条里撤销。'), findsOneWidget);
    await tester.tap(find.text('取消'));
    await tester.pumpAndSettle();
    expect(find.byType(AlertDialog), findsNothing);

    // 重命名弹窗标题与会话管理一致
    await tester.tap(find.byTooltip('会话操作').first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('重命名'));
    await tester.pumpAndSettle();
    expect(find.text('重命名会话'), findsOneWidget);
    await tester.tap(find.text('取消'));
    await tester.pumpAndSettle();
    expect(find.byType(AlertDialog), findsNothing);
  });

  testWidgets('搜索框紧凑：输入过滤对话与 DSH 会话，清除按钮还原', (tester) async {
    await tester.pumpWidget(ProviderScope(
      child: MaterialApp(
        home: Scaffold(
          body: SizedBox(
            width: 264,
            height: 600,
            child: ConversationList(
              conversations: const [_conversation, _running],
              selectedId: null,
              onSelect: (_) {},
              onDeleted: (_) {},
              dshSessions: const [SessionSummary(sessionId: 'session-abc', title: '引擎会话')],
            ),
          ),
        ),
      ),
    ));
    await tester.pump();
    expect(tester.getSize(find.byType(TextField)).height, 34);
    expect(find.text('搜索对话'), findsOneWidget);
    expect(find.byTooltip('清除搜索'), findsNothing);
    expect(find.text('修一个 bug'), findsOneWidget);

    await tester.enterText(find.byType(TextField), 'bug');
    await tester.pump();
    expect(find.text('修一个 bug'), findsOneWidget);
    expect(find.text('跑一个任务'), findsNothing);
    expect(find.text('引擎会话'), findsNothing);
    expect(find.byTooltip('清除搜索'), findsOneWidget);

    await tester.enterText(find.byType(TextField), '引擎');
    await tester.pump();
    expect(find.text('修一个 bug'), findsNothing);
    expect(find.text('引擎会话'), findsOneWidget);

    await tester.tap(find.byTooltip('清除搜索'));
    await tester.pump();
    expect(find.text('修一个 bug'), findsOneWidget);
    expect(find.text('跑一个任务'), findsOneWidget);
    expect(find.text('引擎会话'), findsOneWidget);
    expect(find.byTooltip('清除搜索'), findsNothing);
    expect(tester.widget<TextField>(find.byType(TextField)).controller?.text, '');
  });

  testWidgets('筛选「运行中」：只留运行中的对话，DSH 会话隐藏（宿主列表无运行状态）', (tester) async {
    await tester.pumpWidget(ProviderScope(
      child: MaterialApp(
        home: Scaffold(
          body: SizedBox(
            width: 264,
            height: 600,
            child: ConversationList(
              conversations: const [_conversation, _running],
              selectedId: null,
              onSelect: (_) {},
              onDeleted: (_) {},
              dshSessions: const [SessionSummary(sessionId: 's-1')],
              filter: ConversationFilter.running,
            ),
          ),
        ),
      ),
    ));
    await tester.pump();
    expect(find.text('跑一个任务'), findsOneWidget);
    expect(find.text('修一个 bug'), findsNothing);
    expect(find.text('s-1'), findsNothing);
    expect(find.text('DSH'), findsNothing);
    expect(find.byTooltip('会话操作'), findsNothing);
  });

  testWidgets('筛选后无匹配显示「没有匹配的对话」', (tester) async {
    await tester.pumpWidget(ProviderScope(
      child: MaterialApp(
        home: Scaffold(
          body: SizedBox(
            width: 264,
            height: 600,
            child: ConversationList(
              conversations: const [_conversation],
              selectedId: null,
              onSelect: (_) {},
              onDeleted: (_) {},
              filter: ConversationFilter.pending,
            ),
          ),
        ),
      ),
    ));
    await tester.pumpAndSettle();
    expect(find.text('没有匹配的对话'), findsOneWidget);
  });
}
