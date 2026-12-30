import 'package:fleet/client/dto.dart';
import 'package:fleet/client/sse.dart';
import 'package:fleet/state/conversation.dart';
import 'package:fleet/state/timeline.dart';
import 'package:fleet/ui/agents/agents_sidebar.dart';
import 'package:fleet/ui/agents/bot_group.dart';
import 'package:fleet/ui/agents/conversation_rows.dart';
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

// 侧栏只有 w1 组展开：没动过的组跟随选中机器人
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
}) async {
  await tester.pumpWidget(
    ProviderScope(
      overrides: [conversationProvider.overrideWith2(_LiveController.new)],
      child: MaterialApp(
        home: Scaffold(
          body: SizedBox(
            width: 264,
            height: 600,
            child: AgentsSidebar(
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

void main() {
  testWidgets('分组列表：组头名称 + 时间，展开组显示对话 / DSH 会话行，点组头展开并选中', (tester) async {
    String? selected;
    String? selectedConversation;
    await _pumpSidebar(tester, onSelectWorkspace: (id) => selected = id, onSelectConversation: (id) => selectedConversation = id);
    expect(find.text('机器人 · 2'), findsOneWidget);
    expect(find.byTooltip('创建机器人'), findsOneWidget);
    expect(find.text('alpha'), findsOneWidget);
    expect(find.text('beta'), findsOneWidget);
    // w1 展开：对话行 + DSH 会话行；w2 折叠：第二行预览
    expect(find.text('修一个 bug'), findsOneWidget);
    expect(find.text('DSH 会话'), findsOneWidget);
    expect(find.text('正在执行'), findsOneWidget);
    expect(find.text('跑一个任务'), findsNothing);

    // 最近消息倒序：beta（03:00）在 alpha（02:00）前
    await tester.tap(find.descendant(of: find.byType(BotGroup).first, matching: find.text('beta')));
    await tester.pump();
    expect(selected, 'w2');
    expect(find.text('跑一个任务'), findsOneWidget);
    expect(find.text('正在执行'), findsNothing);

    await tester.tap(find.text('修一个 bug'));
    expect(selectedConversation, 'c1');
  });

  testWidgets('chevron 只开合不选中；折叠组头显示预览，展开后隐藏', (tester) async {
    String? selected;
    await _pumpSidebar(tester, onSelectWorkspace: (id) => selected = id);
    // alpha 组展开中（跟随选中机器人），beta 组折叠
    final chevron = find.descendant(of: find.byType(BotGroup).last, matching: find.byIcon(Icons.expand_more_rounded));
    expect(chevron, findsOneWidget);
    await tester.tap(chevron);
    await tester.pump();
    expect(selected, isNull);
    expect(find.text('修一个 bug'), findsNothing);
    expect(find.text('已经修好了'), findsOneWidget);
    expect(find.byIcon(Icons.chevron_right_rounded), findsNWidgets(2));
  });

  testWidgets('搜索强制全部展开：机器人级先筛（名称 / 路径 / 预览 / 任一行），组内行按命中过滤、无命中显示全部行', (tester) async {
    // 搜索框里输入的文本本身也会被 find.text 命中，组内断言限定在分组里找
    Finder inGroups(String text) => find.descendant(of: find.byType(BotGroup), matching: find.text(text));
    await _pumpSidebar(tester);
    await tester.enterText(find.byType(TextField), 'DSH');
    await tester.pump();
    expect(inGroups('alpha'), findsOneWidget);
    expect(inGroups('beta'), findsNothing);
    // 会话行按标题过滤，对话行无命中回退全部
    expect(inGroups('DSH 会话'), findsOneWidget);
    expect(inGroups('另一个会话'), findsNothing);
    expect(inGroups('修一个 bug'), findsOneWidget);
    expect(find.byTooltip('清除搜索'), findsOneWidget);

    // 只搜到 beta（预览命中）：全部展开，beta 的对话行也露出来
    await tester.enterText(find.byType(TextField), '正在执行');
    await tester.pump();
    expect(inGroups('alpha'), findsNothing);
    expect(inGroups('beta'), findsOneWidget);
    expect(inGroups('跑一个任务'), findsOneWidget);

    await tester.tap(find.byTooltip('清除搜索'));
    await tester.pump();
    // 清除后回到跟随选中机器人展开：beta 折叠只剩预览
    expect(inGroups('跑一个任务'), findsNothing);
    expect(inGroups('正在执行'), findsOneWidget);
  });

  testWidgets('筛选 chips：运行中 / 待确认按机器人过滤，无结果显示「没有匹配的机器人」', (tester) async {
    Finder inGroups(String text) => find.descendant(of: find.byType(BotGroup), matching: find.text(text));
    await _pumpSidebar(tester, pendingRequests: const {'c1': 2});
    expect(inGroups('alpha'), findsOneWidget);
    expect(inGroups('beta'), findsOneWidget);

    await tester.tap(find.text('运行中'));
    await tester.pump();
    expect(inGroups('alpha'), findsNothing);
    expect(inGroups('beta'), findsOneWidget);

    await tester.tap(find.text('待确认'));
    await tester.pump();
    expect(inGroups('alpha'), findsOneWidget);
    expect(inGroups('beta'), findsNothing);

    await tester.tap(find.text('运行中'));
    await tester.pump();
    await tester.enterText(find.byType(TextField), 'alpha');
    await tester.pump();
    expect(find.text('没有匹配的机器人'), findsOneWidget);

    await tester.tap(find.text('全部'));
    await tester.pump();
    expect(inGroups('alpha'), findsOneWidget);
  });

  testWidgets('选中对话行高亮；选中空草稿常显在组内最前', (tester) async {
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
    await _pumpSidebar(tester, selectedConversationId: 'c-draft', selectedDraft: draft);
    final rows = tester.widgetList<ConversationRow>(find.byType(ConversationRow)).toList();
    expect(rows.first.conversation.id, 'c-draft');
    expect(rows.first.selected, isTrue);
    expect(find.text('新对话'), findsOneWidget);
  });

  testWidgets('展开或选中的组头露出新建对话与机器人操作菜单', (tester) async {
    String? createdFor;
    await _pumpSidebar(tester, onCreateConversation: (id) => createdFor = id);
    expect(find.byTooltip('新建对话'), findsOneWidget);
    expect(find.byTooltip('机器人操作'), findsOneWidget);

    await tester.tap(find.byTooltip('新建对话'));
    expect(createdFor, 'w1');

    await tester.tap(find.byTooltip('机器人操作'));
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

  testWidgets('未读徽标聚合显示在组头；没有机器人和无匹配各显示空态', (tester) async {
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
    expect(find.text('1'), findsOneWidget);

    await _pumpSidebar(tester, workspaces: const [], conversations: const [], dshSessions: const [], selectedWorkspaceId: null);
    expect(find.text('还没有机器人'), findsOneWidget);
    expect(find.text('机器人 · 0'), findsOneWidget);
  });
}
