import 'package:fleet/client/dto.dart';
import 'package:fleet/client/sse.dart';
import 'package:fleet/state/conversation.dart';
import 'package:fleet/state/timeline.dart';
import 'package:fleet/ui/agents/agents_sidebar.dart';
import 'package:fleet/ui/agents/bot_row.dart';
import 'package:fleet/ui/agents/conversation_list_column.dart';
import 'package:fleet/ui/agents/conversation_rows.dart';
import 'package:fleet/ui/shell/sidebar_frame.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

// 覆盖 build() 不起 SSE：选中行会 watch conversationProvider
class _LiveController extends ConversationController {
  _LiveController(super.conversationId);

  @override
  ConversationState? build() => ConversationState(conversation: null, timeline: Timeline(), sseStatus: SseStatus.online);
}

const _bot = WorkspaceRecord(id: 'w1', path: '/Users/me/alpha', name: 'alpha', addedAt: '2026-12-01T00:00:00.000Z');
const _other = WorkspaceRecord(id: 'w2', path: '/Users/me/beta', name: 'beta', addedAt: '2026-12-02T00:00:00.000Z');

const _idle = ConversationRecord(
  id: 'c1',
  workspaceId: 'w1',
  agentId: 'claude-code',
  kind: 'claude-code',
  title: '修一个 bug',
  preview: '已经修好了',
  createdAt: '2026-12-28T01:00:00.000Z',
  updatedAt: '2026-12-28T02:00:00.000Z',
  status: 'idle',
  lastSeenAt: '2026-12-28T03:00:00.000Z',
);

const _running = ConversationRecord(
  id: 'c2',
  workspaceId: 'w2',
  agentId: 'codex',
  kind: 'codex',
  title: '跑一个任务',
  preview: '正在执行',
  createdAt: '2026-12-28T01:00:00.000Z',
  updatedAt: '2026-12-28T03:00:00.000Z',
  status: 'running',
);

const _session = SessionSummary(sessionId: 's1', cwd: '/Users/me/alpha', title: 'DSH 会话');
const _session2 = SessionSummary(sessionId: 's2', cwd: '/Users/me/alpha', title: '另一个会话');

Future<void> _pumpSidebar(
  WidgetTester tester, {
  List<WorkspaceRecord> workspaces = const [_bot, _other],
  List<ConversationRecord> conversations = const [_idle, _running],
  List<SessionSummary> dshSessions = const [_session, _session2],
  Map<String, int> pendingRequests = const {},
  String? selectedWorkspaceId = 'w1',
  String? selectedConversationId,
  String? selectedSessionId,
  ConversationRecord? selectedDraft,
  void Function(String id)? onSelectWorkspace,
  void Function(String id)? onSelectConversation,
  void Function(String id)? onSelectSession,
  void Function(String workspaceId)? onCreateConversation,
  bool conversationCollapsed = false,
  VoidCallback? onToggleConversationColumn,
}) async {
  await tester.pumpWidget(
    ProviderScope(
      overrides: [conversationProvider.overrideWith2(_LiveController.new)],
      child: MaterialApp(
        home: Scaffold(
          body: SizedBox(
            width: agentsSidebarWidth(conversationCollapsed),
            height: 600,
            child: AgentsSidebar(
              conversationCollapsed: conversationCollapsed,
              onToggleConversationColumn: onToggleConversationColumn ?? () {},
              workspaces: workspaces,
              conversations: conversations,
              dshSessions: dshSessions,
              pendingRequests: pendingRequests,
              selectedWorkspaceId: selectedWorkspaceId,
              selectedConversationId: selectedConversationId,
              selectedSessionId: selectedSessionId,
              selectedDraft: selectedDraft,
              agentLabels: const {'claude-code': 'Claude Code', 'codex': 'Codex'},
              onSelectWorkspace: onSelectWorkspace ?? (_) {},
              onSelectConversation: onSelectConversation ?? (_) {},
              onSelectSession: onSelectSession ?? (_) {},
              onCreateConversation: onCreateConversation ?? (_) {},
              onAddBot: () {},
              onConversationDeleted: (_) {},
            ),
          ),
        ),
      ),
    ),
  );
  await tester.pump();
}

Finder inBots(String text) => find.descendant(of: find.byType(BotRow), matching: find.text(text));
Finder inConversations(String text) => find.descendant(of: find.byType(ConversationListColumn), matching: find.text(text));

void main() {
  testWidgets('两列并排：左列机器人（扁平行），右列选中机器人的会话列表；点机器人 / 会话行回调', (tester) async {
    String? selectedWorkspace;
    String? selectedConversation;
    String? selectedSession;
    await _pumpSidebar(
      tester,
      onSelectWorkspace: (id) => selectedWorkspace = id,
      onSelectConversation: (id) => selectedConversation = id,
      onSelectSession: (id) => selectedSession = id,
    );
    expect(find.text('机器人 · 2'), findsOneWidget);
    expect(find.byTooltip('创建机器人'), findsOneWidget);
    expect(inBots('alpha'), findsOneWidget);
    expect(inBots('beta'), findsOneWidget);
    expect(find.byType(BotRow), findsNWidgets(2));
    // 右列只显示选中机器人 alpha 的会话：beta 的对话标题不出现（beta 行只露它的预览）
    expect(inConversations('alpha'), findsOneWidget);
    expect(inConversations('修一个 bug'), findsOneWidget);
    expect(inConversations('DSH 会话'), findsOneWidget);
    expect(find.text('跑一个任务'), findsNothing);
    expect(inBots('正在执行'), findsOneWidget);

    await tester.tap(inBots('beta'));
    expect(selectedWorkspace, 'w2');
    await tester.tap(inConversations('修一个 bug'));
    expect(selectedConversation, 'c1');
    await tester.tap(inConversations('DSH 会话'));
    expect(selectedSession, 's1');
  });

  testWidgets('搜索只筛机器人列（名称 / 路径 / 预览 / 任一行），会话列不受影响；清除恢复', (tester) async {
    await _pumpSidebar(tester);
    await tester.enterText(find.byType(TextField), 'DSH');
    await tester.pump();
    expect(find.byType(BotRow), findsOneWidget);
    expect(inBots('alpha'), findsOneWidget);
    expect(inBots('beta'), findsNothing);
    expect(find.byTooltip('清除搜索'), findsOneWidget);
    // 搜索不隐藏右列选中机器人的会话
    expect(inConversations('修一个 bug'), findsOneWidget);

    await tester.enterText(find.byType(TextField), '正在执行');
    await tester.pump();
    expect(find.byType(BotRow), findsOneWidget);
    expect(inBots('beta'), findsOneWidget);
    expect(inConversations('alpha'), findsOneWidget);

    await tester.tap(find.byTooltip('清除搜索'));
    await tester.pump();
    expect(find.byType(BotRow), findsNWidgets(2));
  });

  testWidgets('筛选 chips：运行中 / 待确认按机器人过滤，无结果显示「没有匹配的机器人」', (tester) async {
    await _pumpSidebar(tester, pendingRequests: const {'c1': 2});
    expect(find.byType(BotRow), findsNWidgets(2));

    await tester.tap(find.text('运行中'));
    await tester.pump();
    expect(find.byType(BotRow), findsOneWidget);
    expect(inBots('beta'), findsOneWidget);

    await tester.tap(find.text('待确认'));
    await tester.pump();
    expect(find.byType(BotRow), findsOneWidget);
    expect(inBots('alpha'), findsOneWidget);

    await tester.enterText(find.byType(TextField), 'beta');
    await tester.pump();
    expect(find.text('没有匹配的机器人'), findsOneWidget);

    await tester.tap(find.text('全部'));
    await tester.pump();
    expect(find.byType(BotRow), findsOneWidget);
    await tester.tap(find.byTooltip('清除搜索'));
    await tester.pump();
    expect(find.byType(BotRow), findsNWidgets(2));
  });

  testWidgets('选中机器人行露出操作菜单、其余行显时间；悬停也露出；菜单项可点中', (tester) async {
    await _pumpSidebar(tester);
    expect(find.byTooltip('机器人操作'), findsOneWidget);
    // 非选中行尾部是最近时间（2026-12-28 → 12-28）
    expect(inBots('12-28'), findsOneWidget);

    // 按最近消息倒序：beta（03:00）在前，选中的 alpha 在后；悬停未选中的 beta 行
    final mouse = TestPointer(1, PointerDeviceKind.mouse);
    await tester.sendEventToBinding(mouse.hover(tester.getCenter(find.byType(BotRow).first)));
    await tester.pumpAndSettle();
    expect(find.byTooltip('机器人操作'), findsNWidgets(2));

    await tester.tap(find.byTooltip('机器人操作').first);
    await tester.pumpAndSettle();
    expect(find.text('记忆'), findsOneWidget);
    expect(find.text('移除机器人'), findsOneWidget);
    // 菜单项要真的能点中（PopupMenuButton.constraints 约束的是菜单，误传会把菜单压成一点）
    await tester.tap(find.text('重命名机器人'));
    await tester.pumpAndSettle();
    expect(find.widgetWithText(AlertDialog, '重命名机器人'), findsOneWidget);
    await tester.tap(find.text('取消'));
    await tester.pumpAndSettle();
    expect(find.byType(AlertDialog), findsNothing);
  });

  testWidgets('会话列：头部机器人名 + 新建对话；空态「还没有对话」；无机器人时两列空态', (tester) async {
    String? createdFor;
    await _pumpSidebar(tester, workspaces: const [_bot], conversations: const [], dshSessions: const [], onCreateConversation: (id) => createdFor = id);
    expect(inConversations('alpha'), findsOneWidget);
    expect(inConversations('还没有对话'), findsOneWidget);
    final create = find.descendant(of: find.byType(AgentsSidebar), matching: find.byTooltip('新建对话'));
    expect(create, findsOneWidget);
    await tester.tap(create);
    expect(createdFor, 'w1');

    await _pumpSidebar(tester, workspaces: const [], conversations: const [], dshSessions: const [], selectedWorkspaceId: null);
    expect(find.text('还没有机器人'), findsOneWidget);
    expect(find.text('机器人 · 0'), findsOneWidget);
    expect(inConversations('会话'), findsOneWidget);
    expect(find.descendant(of: find.byType(ConversationListColumn), matching: find.byTooltip('新建对话')), findsNothing);
    expect(find.descendant(of: find.byType(ConversationListColumn), matching: find.byType(ListTile)), findsNothing);
  });

  testWidgets('会话列行序：选中草稿 → 置顶对话 → 置顶 DSH 会话 → 其余对话 → 其余 DSH 会话', (tester) async {
    const draft = ConversationRecord(
      id: 'c-draft',
      workspaceId: 'w1',
      agentId: 'claude-code',
      kind: 'claude-code',
      title: '',
      createdAt: '2026-12-28T06:00:00.000Z',
      updatedAt: '2026-12-28T06:00:00.000Z',
      status: 'idle',
    );
    const pinnedConv = ConversationRecord(
      id: 'c-pin',
      workspaceId: 'w1',
      agentId: 'claude-code',
      kind: 'claude-code',
      title: '置顶对话',
      createdAt: '2026-12-28T00:00:00.000Z',
      updatedAt: '2026-12-28T00:00:00.000Z',
      status: 'idle',
      pinned: true,
    );
    const pinnedSession = SessionSummary(sessionId: 's-pin', cwd: '/Users/me/alpha', title: '置顶会话', pinned: true);
    await _pumpSidebar(
      tester,
      conversations: const [_idle, pinnedConv],
      dshSessions: const [_session, pinnedSession],
      selectedConversationId: 'c-draft',
      selectedDraft: draft,
    );
    final rows = tester.widgetList<ConversationRow>(find.byType(ConversationRow)).toList();
    expect(rows.first.conversation.id, 'c-draft');
    expect(rows.first.selected, isTrue);
    expect(rows[1].conversation.id, 'c-pin');
    expect(rows[2].conversation.id, 'c1');
    final sessions = tester.widgetList<DshSessionRow>(find.byType(DshSessionRow)).toList();
    expect(sessions.map((row) => row.session.sessionId), ['s-pin', 's1']);
    expect(inConversations('新对话'), findsOneWidget);
  });

  testWidgets('未读徽标聚合显示在机器人行', (tester) async {
    const unread = ConversationRecord(
      id: 'u1',
      workspaceId: 'w1',
      agentId: 'claude-code',
      kind: 'claude-code',
      title: '等回复',
      preview: '新回复',
      createdAt: '2026-12-28T01:00:00.000Z',
      updatedAt: '2026-12-28T05:00:00.000Z',
      status: 'idle',
      lastSeenAt: '2026-12-28T02:00:00.000Z',
    );
    await _pumpSidebar(tester, conversations: const [_idle, unread, _running]);
    expect(find.byType(UnreadBadge), findsOneWidget);
    expect(find.descendant(of: find.byType(UnreadBadge), matching: find.text('1')), findsOneWidget);
  });

  testWidgets('会话列收起：只渲染机器人列，机器人列头露出「展开会话列表」钮，点按回调', (tester) async {
    var toggled = 0;
    String? selected;
    await _pumpSidebar(
      tester,
      conversationCollapsed: true,
      onToggleConversationColumn: () => toggled++,
      onSelectWorkspace: (id) => selected = id,
    );
    expect(find.byType(ConversationListColumn), findsNothing);
    expect(find.byTooltip('展开会话列表'), findsOneWidget);
    expect(find.byTooltip('收起会话列表'), findsNothing);
    expect(find.byType(BotRow), findsNWidgets(2));
    // 收起时机器人列照常可选
    await tester.tap(inBots('beta'));
    expect(selected, 'w2');
    await tester.tap(find.byTooltip('展开会话列表'));
    expect(toggled, 1);
  });

  testWidgets('会话列展开：头部「收起会话列表」钮点按回调；机器人列头不显展开钮', (tester) async {
    var toggled = 0;
    await _pumpSidebar(tester, onToggleConversationColumn: () => toggled++);
    expect(find.byType(ConversationListColumn), findsOneWidget);
    expect(find.byTooltip('展开会话列表'), findsNothing);
    expect(find.byTooltip('收起会话列表'), findsOneWidget);
    await tester.tap(find.byTooltip('收起会话列表'));
    expect(toggled, 1);
  });

}
