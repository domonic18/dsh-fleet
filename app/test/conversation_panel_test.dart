import 'package:fleet/client/dto.dart';
import 'package:fleet/client/sse.dart';
import 'package:fleet/state/conversation.dart';
import 'package:fleet/state/timeline.dart';
import 'package:fleet/ui/agents/bot_avatar.dart';
import 'package:fleet/ui/agents/conversation_panel.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

const _workspace = WorkspaceRecord(id: 'w1', path: '/Users/me/alpha', name: 'alpha', addedAt: '2026-12-01T00:00:00.000Z');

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

// 覆盖 build() 不起 SSE
class _IdleController extends ConversationController {
  _IdleController(super.conversationId);

  @override
  ConversationState? build() => ConversationState(conversation: _conversation, timeline: Timeline(), sseStatus: SseStatus.online);
}

void main() {
  testWidgets('对话面板：机器人名 + 新建对话 + 机器人操作菜单 + 收起，列出对话与 DSH 会话', (tester) async {
    var created = '';
    var closed = 0;
    await tester.pumpWidget(
      ProviderScope(
        overrides: [conversationProvider.overrideWith2(_IdleController.new)],
        child: MaterialApp(
          home: Scaffold(
            body: SizedBox(
              width: 264,
              height: 600,
              child: ConversationPanel(
                workspace: _workspace,
                conversations: const [_conversation],
                dshSessions: const [SessionSummary(sessionId: 's-1')],
                selectedConversationId: 'c1',
                selectedSessionId: null,
                agentLabels: const {},
                workspacePaths: const {'w1': '/Users/me/alpha'},
                home: '/Users/me',
                onSelectConversation: (_) {},
                onSelectSession: (_) {},
                onConversationDeleted: (_) {},
                onCreateConversation: (id) => created = id,
                onClose: () => closed++,
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    expect(find.text('alpha'), findsOneWidget);
    expect(find.text('修一个 bug'), findsOneWidget);
    expect(find.text('s-1'), findsOneWidget);
    expect(tester.widget<BotAvatar>(find.byType(BotAvatar)).size, 22);

    await tester.tap(find.byTooltip('新建对话'));
    expect(created, 'w1');

    await tester.tap(find.byTooltip('收起对话列表'));
    expect(closed, 1);

    await tester.tap(find.byTooltip('机器人操作'));
    await tester.pumpAndSettle();
    expect(find.text('更换头像'), findsOneWidget);
    expect(find.text('重命名机器人'), findsOneWidget);
    expect(find.text('置顶'), findsOneWidget);
    expect(find.text('移除机器人'), findsOneWidget);
  });
}
