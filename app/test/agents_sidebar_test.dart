import 'package:fleet/client/dto.dart';
import 'package:fleet/ui/agents/agents_sidebar.dart';
import 'package:fleet/ui/agents/list_groups.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

const _idle = ConversationRecord(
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

Future<void> _pumpSidebar(WidgetTester tester) async {
  await tester.pumpWidget(
    ProviderScope(
      child: MaterialApp(
        home: Scaffold(
          body: SizedBox(
            width: 264,
            height: 600,
            child: AgentsSidebar(
              workspaces: const [],
              conversationCounts: const {},
              workspaceId: null,
              conversations: const [_idle, _running],
              agentLabels: const {},
              conversationId: null,
              workspacePaths: const {},
              home: '/Users/me',
              nativeSessions: const [SessionSummary(sessionId: 's-1', cwd: '/Users/me/native')],
              selectedSessionId: null,
              onSelectWorkspace: (_) {},
              onSelectConversation: (_) {},
              onSelectSession: (_) {},
              onConversationDeleted: (_) {},
              onAddWorkspace: () {},
              onCreateConversation: (_) {},
            ),
          ),
        ),
      ),
    ),
  );
  // 运行中图标是无限往复动画，不能 pumpAndSettle
  await tester.pump();
}

// 弹出菜单有开合动画但列表里有无限动效：用固定时长推进代替 pumpAndSettle
Future<void> _settleMenu(WidgetTester tester) async {
  for (var i = 0; i < 6; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

void main() {
  testWidgets('「最近」头部筛选菜单：切「运行中」后标题带筛选名、列表只剩运行中对话、原生会话隐藏', (tester) async {
    await _pumpSidebar(tester);
    expect(find.text('最近'), findsOneWidget);
    expect(find.text('修一个 bug'), findsOneWidget);
    expect(find.text('原生会话'), findsOneWidget);

    await tester.tap(find.byTooltip('筛选对话'));
    await _settleMenu(tester);
    await tester.tap(find.widgetWithText(CheckedPopupMenuItem<ConversationFilter>, '运行中'));
    await _settleMenu(tester);
    expect(find.text('最近 · 运行中'), findsOneWidget);
    expect(find.text('跑一个任务'), findsOneWidget);
    expect(find.text('修一个 bug'), findsNothing);
    expect(find.text('原生会话'), findsNothing);

    // 切回全部恢复
    await tester.tap(find.byTooltip('筛选对话'));
    await _settleMenu(tester);
    await tester.tap(find.widgetWithText(CheckedPopupMenuItem<ConversationFilter>, '全部'));
    await _settleMenu(tester);
    expect(find.text('最近'), findsOneWidget);
    expect(find.text('修一个 bug'), findsOneWidget);
    expect(find.text('原生会话'), findsOneWidget);
  });
}
