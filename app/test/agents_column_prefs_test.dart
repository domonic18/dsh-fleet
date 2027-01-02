import 'package:fleet/client/prefs.dart';
import 'package:fleet/state/session_selection.dart';
import 'package:fleet/state/shell_nav.dart';
import 'package:fleet/ui/agents/agents_page.dart';
import 'package:fleet/ui/agents/create/new_chat_page.dart';
import 'package:fleet/ui/agents/list/agents_sidebar.dart';
import 'package:fleet/ui/agents/list/bot_row.dart';
import 'package:fleet/ui/agents/list/conversation_list_column.dart';
import 'package:fleet/ui/agents/conversation_view.dart';
import 'package:fleet/ui/agents/empty_chat.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'agents_page_pump_fixture.dart';

void main() {
  testWidgets('新建对话请求：按标题栏 [+] 触发，打开全页新建对话，默认机器人 = 当前选中', (tester) async {
    await apPumpPage(tester);
    final container = ProviderScope.containerOf(tester.element(find.byType(AgentsPage)));
    container.read(sessionSelectionProvider.notifier).selectWorkspace('w3');
    await tester.pumpAndSettle();
    expect(find.byType(EmptyChat), findsOneWidget);

    container.read(newChatRequestProvider.notifier).request();
    await tester.pumpAndSettle();
    expect(find.byType(NewChatPage), findsOneWidget);
    expect(find.text('今天要做什么？'), findsOneWidget);
    expect(find.text('gamma'), findsOneWidget);
    await tester.tap(find.byTooltip('返回'));
    await tester.pumpAndSettle();
    expect(find.byType(NewChatPage), findsNothing);
  });

  testWidgets('侧栏收起偏好持久化：收起后侧栏不渲染，机器人名仍在标题胶囊', (tester) async {
    writePref('fleet.sidebarCollapsed', '1');
    await apPumpPage(tester);
    expect(find.byType(AgentsSidebar), findsNothing);
    expect(find.byType(ConversationView), findsOneWidget);
    expect(find.text('本机 · alpha'), findsOneWidget);

    // 偏好在 provider build 时读一次：换值要换容器
    writePref('fleet.sidebarCollapsed', '0');
    await apPumpPage(tester);
    expect(find.byType(AgentsSidebar), findsOneWidget);
    expect(find.byType(BotRow), findsNWidgets(3));
  });

  testWidgets('会话列默认收起：只有机器人列，点机器人直接切主区会话；展开钮露出会话列并落盘，再点收起', (tester) async {
    await apPumpPage(tester, conversationCollapsed: null);
    expect(find.byType(ConversationListColumn), findsNothing);
    expect(inSidebar('alpha'), findsOneWidget);
    expect(tester.widget<ConversationView>(find.byType(ConversationView)).conversationId, 'c2');

    // 点机器人：主区直接切到它的最近会话
    await tester.tap(inSidebar('beta'));
    await tester.pumpAndSettle();
    expect(tester.widget<ConversationView>(find.byType(ConversationView)).conversationId, 'c3');

    // 点「展开会话列表」：会话列出现（beta 的对话），偏好落盘
    await tester.tap(find.byTooltip('展开会话列表'));
    await tester.pumpAndSettle();
    expect(readPref('fleet.conversationColumnCollapsed'), '0');
    expect(find.byType(ConversationListColumn), findsOneWidget);
    expect(find.descendant(of: find.byType(ConversationListColumn), matching: find.text('beta 对话')), findsOneWidget);

    // 再点「收起会话列表」：会话列消失，偏好落盘
    await tester.tap(find.byTooltip('收起会话列表'));
    await tester.pumpAndSettle();
    expect(readPref('fleet.conversationColumnCollapsed'), '1');
    expect(find.byType(ConversationListColumn), findsNothing);
    expect(tester.widget<ConversationView>(find.byType(ConversationView)).conversationId, 'c3');
  });

  testWidgets('会话列展开偏好跨刷新保持：偏好为展开时重开就有会话列，收起偏好同样保持', (tester) async {
    await apPumpPage(tester);
    expect(find.byType(ConversationListColumn), findsOneWidget);
    await apPumpPage(tester, conversationCollapsed: true);
    expect(find.byType(ConversationListColumn), findsNothing);
    await apPumpPage(tester, conversationCollapsed: true);
    expect(readPref('fleet.conversationColumnCollapsed'), '1');
    expect(find.byType(ConversationListColumn), findsNothing);
  });
}
