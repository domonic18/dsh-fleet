import 'package:fleet/client/dto.dart';
import 'package:fleet/client/prefs.dart';
import 'package:fleet/state/session_selection.dart';
import 'package:fleet/ui/agents/list/agents_sidebar.dart';
import 'package:fleet/ui/agents/list/bot_row.dart';
import 'package:fleet/ui/agents/list/conversation_list_column.dart';
import 'package:fleet/ui/agents/list/conversation_rows.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'agents_sidebar_fixture.dart';

void main() {
  testWidgets('两列并排：左列机器人（扁平行），右列选中机器人的会话列表；点机器人 / 会话行写进选中态', (tester) async {
    final container = await pumpSidebar(tester);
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

    await tester.tap(inConversations('修一个 bug'));
    expect(container.read(sessionSelectionProvider), const ConversationSelection('w1', 'c1'));
    await tester.tap(inConversations('DSH 会话'));
    expect(container.read(sessionSelectionProvider), const DshSessionSelection('w1', 's1'));
    await tester.tap(inBots('beta'));
    expect(container.read(sessionSelectionProvider), const BotSelection('w2'));
  });

  testWidgets('搜索只筛机器人列（名称 / 路径 / 预览 / 任一行），会话列不受影响；清除恢复', (tester) async {
    await pumpSidebar(tester);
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
    await pumpSidebar(tester, pendingRequests: const {'c1': 2});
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
    await pumpSidebar(tester);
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
    await pumpSidebar(
      tester,
      workspaces: const [bot],
      conversations: const [],
      dshSessions: const [],
      onCreateConversation: (id) => createdFor = id,
    );
    expect(inConversations('alpha'), findsOneWidget);
    expect(inConversations('还没有对话'), findsOneWidget);
    final create = find.descendant(of: find.byType(AgentsSidebar), matching: find.byTooltip('新建对话'));
    expect(create, findsOneWidget);
    await tester.tap(create);
    expect(createdFor, 'w1');

    await pumpSidebar(
      tester,
      workspaces: const [],
      conversations: const [],
      dshSessions: const [],
      selectedWorkspaceId: null,
    );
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
      status: ConversationStatus.idle,
    );
    const pinnedConv = ConversationRecord(
      id: 'c-pin',
      workspaceId: 'w1',
      agentId: 'claude-code',
      kind: 'claude-code',
      title: '置顶对话',
      createdAt: '2026-12-28T00:00:00.000Z',
      updatedAt: '2026-12-28T00:00:00.000Z',
      status: ConversationStatus.idle,
      pinned: true,
    );
    const pinnedSession = SessionSummary(sessionId: 's-pin', cwd: '/Users/me/alpha', title: '置顶会话', pinned: true);
    await pumpSidebar(
      tester,
      conversations: const [idle, pinnedConv, draft],
      dshSessions: const [session, pinnedSession],
      selectedConversationId: 'c-draft',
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
      status: ConversationStatus.idle,
      lastSeenAt: '2026-12-28T02:00:00.000Z',
    );
    await pumpSidebar(tester, conversations: const [idle, unread, running]);
    expect(find.byType(UnreadBadge), findsOneWidget);
    expect(find.descendant(of: find.byType(UnreadBadge), matching: find.text('1')), findsOneWidget);
  });

  testWidgets('会话列收起：只渲染机器人列，机器人列头露出「展开会话列表」钮，点按写回偏好', (tester) async {
    final container = await pumpSidebar(tester, conversationCollapsed: true);
    expect(find.byType(ConversationListColumn), findsNothing);
    expect(find.byTooltip('展开会话列表'), findsOneWidget);
    expect(find.byTooltip('收起会话列表'), findsNothing);
    expect(find.byType(BotRow), findsNWidgets(2));
    // 收起时机器人列照常可选
    await tester.tap(inBots('beta'));
    expect(container.read(sessionSelectionProvider), const BotSelection('w2'));
    await tester.tap(find.byTooltip('展开会话列表'));
    await tester.pump();
    expect(readPref('fleet.conversationColumnCollapsed'), '0');
    expect(find.byType(ConversationListColumn), findsOneWidget);
  });

  testWidgets('会话列展开：头部「收起会话列表」钮点按写回偏好；机器人列头不显展开钮', (tester) async {
    await pumpSidebar(tester);
    expect(find.byType(ConversationListColumn), findsOneWidget);
    expect(find.byTooltip('展开会话列表'), findsNothing);
    expect(find.byTooltip('收起会话列表'), findsOneWidget);
    await tester.tap(find.byTooltip('收起会话列表'));
    await tester.pump();
    expect(readPref('fleet.conversationColumnCollapsed'), '1');
    expect(find.byType(ConversationListColumn), findsNothing);
  });
}
