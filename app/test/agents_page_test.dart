import 'package:fleet/client/prefs.dart';
import 'package:fleet/state/file_preview.dart';
import 'package:fleet/state/session_selection.dart';
import 'package:fleet/ui/agents/agents_page.dart';
import 'package:fleet/ui/agents/conversation_view.dart';
import 'package:fleet/ui/agents/files/file_preview_pane.dart';
import 'package:fleet/ui/agents/files/file_tree_tab.dart';
import 'package:fleet/ui/dsh/session_view.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'agents_page_pump_fixture.dart';

void main() {
  testWidgets('打开文件预览不重挂详情面板：文件树过滤框与展开态保留', (tester) async {
    writePref('fleet.detailPanelTab', 'files');
    // 预览列打开时三列并排需要页面区 ≥1102：会话列收起才留得下详情面板
    await apPumpPage(tester, conversationCollapsed: true);
    expect(find.byType(FileTreeTab), findsOneWidget);
    final before = tester.state(find.byType(FileTreeTab));
    final field = find.descendant(of: find.byType(FileTreeTab), matching: find.byType(TextField));
    await tester.enterText(field, 'guide');
    await tester.pump(const Duration(milliseconds: 250));
    final container = ProviderScope.containerOf(tester.element(find.byType(FileTreeTab)));
    container
        .read(filePreviewProvider.notifier)
        .open(workspacePath: '/Users/me/alpha', path: '/Users/me/alpha/README.md');
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.byType(FilePreviewPane), findsOneWidget);
    expect(tester.state(find.byType(FileTreeTab)), same(before));
    expect(tester.widget<TextField>(field).controller?.text, 'guide');
  });

  testWidgets('默认选中最近对话（跳过空草稿）；点组头选机器人，点行选对话', (tester) async {
    await apPumpPage(tester);
    expect(tester.widget<ConversationView>(find.byType(ConversationView)).conversationId, 'c2');
    // 草稿不在列表里，只有选中时才常显
    expect(inSidebar('旧对话'), findsOneWidget);
    expect(find.text('新对话'), findsNothing);
    expect(find.text('本机 · alpha'), findsOneWidget);

    // beta 组按最近消息倒序排在前面；点组头展开并选中该机器人
    await tester.tap(inSidebar('beta'));
    await tester.pumpAndSettle();
    expect(tester.widget<ConversationView>(find.byType(ConversationView)).conversationId, 'c3');
    // alpha 跟随选中收起了：点组头重新展开
    expect(inSidebar('旧对话'), findsNothing);
    await tester.tap(inSidebar('alpha'));
    await tester.pumpAndSettle();
    expect(tester.widget<ConversationView>(find.byType(ConversationView)).conversationId, 'c2');

    await tester.tap(inSidebar('旧对话'));
    await tester.pumpAndSettle();
    expect(tester.widget<ConversationView>(find.byType(ConversationView)).conversationId, 'c1');
  });

  testWidgets('机器人没有外部对话时默认显示同目录的 DSH 会话', (tester) async {
    await apPumpPage(tester, sessions: const [apDshSession]);
    expect(find.byType(DshSessionView), findsNothing);
    expect(find.byType(ConversationView), findsOneWidget);

    await tester.tap(inSidebar('gamma'));
    await tester.pumpAndSettle();
    expect(find.byType(ConversationView), findsNothing);
    expect(tester.widget<DshSessionView>(find.byType(DshSessionView)).sessionId, 's-gamma-123456');
    expect(find.text('本机 · gamma'), findsOneWidget);
  });

  testWidgets('显式选中空草稿时常显在组内最前；切走后草稿被丢弃', (tester) async {
    final app = await apPumpPage(tester);
    final container = ProviderScope.containerOf(tester.element(find.byType(AgentsPage)));
    container.read(sessionSelectionProvider.notifier).selectConversation('c-draft');
    await tester.pumpAndSettle();
    expect(tester.widget<ConversationView>(find.byType(ConversationView)).conversationId, 'c-draft');
    expect(inSidebar('新对话'), findsOneWidget);

    await tester.tap(inSidebar('beta'));
    await tester.pumpAndSettle();
    expect(app.deleted, ['c-draft']);
    expect(inSidebar('新对话'), findsNothing);
  });

  testWidgets('删除正打开的对话经选中态 notifier 撤销重开；期间切走即作废', (tester) async {
    final app = await apPumpPage(tester);
    final container = ProviderScope.containerOf(tester.element(find.byType(AgentsPage)));
    final selection = container.read(sessionSelectionProvider.notifier);
    selection.selectConversation('c1');
    await tester.pumpAndSettle();
    expect(tester.widget<ConversationView>(find.byType(ConversationView)).conversationId, 'c1');

    await app.deleteConversation('c1');
    selection.forgetDeleted('c1');
    await tester.pumpAndSettle();
    // 回落到 alpha 其余对话里最近的
    expect(tester.widget<ConversationView>(find.byType(ConversationView)).conversationId, 'c2');

    app.setConversations(const [apC1, apC2, apC3, apDraft]);
    selection.restoreDeleted('c1');
    await tester.pumpAndSettle();
    expect(tester.widget<ConversationView>(find.byType(ConversationView)).conversationId, 'c1');

    // 删除后切走：撤销不再重开
    await app.deleteConversation('c1');
    selection.forgetDeleted('c1');
    selection.selectConversation('c2');
    app.setConversations(const [apC1, apC2, apC3, apDraft]);
    selection.restoreDeleted('c1');
    await tester.pumpAndSettle();
    expect(tester.widget<ConversationView>(find.byType(ConversationView)).conversationId, 'c2');
  });
}
