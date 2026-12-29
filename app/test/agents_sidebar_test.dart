import 'package:fleet/client/dto.dart';
import 'package:fleet/ui/agents/agents_sidebar.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

final _bot = WorkspaceRecord(
  id: 'w1',
  path: '/Users/me/alpha',
  name: 'alpha',
  addedAt: '2026-12-01T00:00:00.000Z',
);

final _other = WorkspaceRecord(
  id: 'w2',
  path: '/Users/me/beta',
  name: 'beta',
  addedAt: '2026-12-02T00:00:00.000Z',
);

final _idle = ConversationRecord(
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

final _running = ConversationRecord(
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

Future<void> _pumpSidebar(WidgetTester tester, {String? selectedWorkspaceId, void Function(String id)? onSelect}) async {
  await tester.pumpWidget(
    ProviderScope(
      child: MaterialApp(
        home: Scaffold(
          body: SizedBox(
            width: 264,
            height: 600,
            child: AgentsSidebar(
              workspaces: [_bot, _other],
              conversations: [_idle, _running],
              dshSessions: const [],
              selectedWorkspaceId: selectedWorkspaceId,
              onSelectWorkspace: onSelect ?? (_) {},
              onAddBot: () {},
            ),
          ),
        ),
      ),
    ),
  );
  await tester.pump();
}

void main() {
  testWidgets('飞书式机器人消息列表：头像、名称、「机器人」标签、预览与时间，点击选择机器人', (tester) async {
    String? selected;
    await _pumpSidebar(tester, onSelect: (id) => selected = id);
    expect(find.text('消息'), findsOneWidget);
    expect(find.byTooltip('创建机器人'), findsOneWidget);
    expect(find.text('alpha'), findsOneWidget);
    expect(find.text('beta'), findsOneWidget);
    expect(find.text('机器人'), findsNWidgets(2));
    expect(find.text('已经修好了'), findsOneWidget);
    expect(find.text('正在执行'), findsOneWidget);
    expect(find.byIcon(Icons.smart_toy_outlined), findsNWidgets(2));

    await tester.tap(find.text('beta'));
    expect(selected, 'w2');
  });

  testWidgets('未读聚合显示红色计数徽标，已读不显示', (tester) async {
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
    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          home: Scaffold(
            body: SizedBox(
              width: 264,
              height: 600,
              child: AgentsSidebar(
                workspaces: [_bot, _other],
                conversations: [_idle, unread, _running],
                dshSessions: const [],
                selectedWorkspaceId: 'w1',
                onSelectWorkspace: (_) {},
                onAddBot: () {},
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    expect(find.text('1'), findsOneWidget);
    expect(find.text('新回复'), findsOneWidget);
    expect(find.text('alpha'), findsOneWidget);
  });

  testWidgets('筛选 chip 按机器人过滤：运行中/待确认；搜索按名称/路径/预览；无机器人显示空态', (tester) async {
    await _pumpSidebar(tester);
    expect(find.text('alpha'), findsOneWidget);
    expect(find.text('beta'), findsOneWidget);

    await tester.tap(find.text('运行中'));
    await tester.pump();
    expect(find.text('alpha'), findsNothing);
    expect(find.text('beta'), findsOneWidget);

    await tester.tap(find.text('待确认'));
    await tester.pump();
    expect(find.text('没有匹配的机器人'), findsOneWidget);

    await tester.tap(find.text('全部'));
    await tester.pump();
    await tester.enterText(find.byType(TextField), '修好');
    await tester.pump();
    expect(find.text('alpha'), findsOneWidget);
    expect(find.text('beta'), findsNothing);
    expect(find.byTooltip('清除搜索'), findsOneWidget);

    await tester.tap(find.byTooltip('清除搜索'));
    await tester.pump();
    expect(find.text('beta'), findsOneWidget);
  });

  testWidgets('没有机器人时显示「还没有机器人」', (tester) async {
    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          home: Scaffold(
            body: SizedBox(
              width: 264,
              height: 600,
              child: AgentsSidebar(
                workspaces: const [],
                conversations: const [],
                dshSessions: const [],
                selectedWorkspaceId: null,
                onSelectWorkspace: (_) {},
                onAddBot: () {},
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    expect(find.text('还没有机器人'), findsOneWidget);
  });
}
