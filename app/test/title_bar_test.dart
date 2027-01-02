import 'package:fleet/client/dto.dart';
import 'package:fleet/client/prefs.dart';
import 'package:fleet/client/sse.dart';
import 'package:fleet/state/app_state.dart';
import 'package:fleet/state/conversation.dart';
import 'package:fleet/state/detail_panel.dart';
import 'package:fleet/state/session_selection.dart';
import 'package:fleet/state/shell_nav.dart';
import 'package:fleet/state/timeline.dart';
import 'package:fleet/ui/common/widgets.dart' show StatusDot;
import 'package:fleet/ui/shell/app_rail.dart' show railWidth;
import 'package:fleet/ui/shell/columns.dart' show detailPanelMinWidth;
import 'package:fleet/ui/shell/title_bar.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'title_bar_fixture.dart';

void main() {
  testWidgets('选中对话：标题胶囊显示实时标题 + 状态点，模型胶囊显示生效模型，[+] 与操作菜单在', (tester) async {
    await pumpTitleBar(tester, width: 1400);
    expect(titleText(), findsOneWidget);
    expect(tester.widget<Text>(titleText()).data, '修一个 bug');
    expect(
      find.descendant(of: find.byKey(const Key('session-title')), matching: find.byType(StatusDot)),
      findsOneWidget,
    );
    expect(find.text('sonnet'), findsOneWidget);
    expect(find.byTooltip('新建对话'), findsOneWidget);
    expect(find.byTooltip('对话操作'), findsOneWidget);
    expect(find.text('dsh-fleet'), findsOneWidget);
  });
  testWidgets('实时标题优先于快照；ACP 对话不显示模型胶囊', (tester) async {
    LiveTitleBarController.live = ConversationState(
      conversation: const ConversationRecord(
        id: 'c2',
        workspaceId: 'w1',
        agentId: 'mine',
        kind: 'acp',
        title: 'ACP 实时标题',
        createdAt: '',
        updatedAt: '',
        status: ConversationStatus.running,
      ),
      timeline: Timeline(),
      sseStatus: SseStatus.online,
    );
    await pumpTitleBar(tester, width: 1400, live: true);
    final container = ProviderScope.containerOf(tester.element(find.byType(TitleBar)));
    container.read(sessionSelectionProvider.notifier).selectConversation('c2');
    await tester.pumpAndSettle();
    expect(tester.widget<Text>(titleText()).data, 'ACP 实时标题');
    expect(find.text('sonnet'), findsNothing);
    expect(find.text('dsh-fleet'), findsOneWidget);
    LiveTitleBarController.live = null;
  });
  testWidgets('模型胶囊：点开锚定菜单，选模型后写回对话配置', (tester) async {
    await pumpTitleBar(tester, width: 1400);
    await tester.tap(find.text('sonnet'));
    await tester.pumpAndSettle();
    expect(find.text('模型'), findsOneWidget);
    expect(find.text('切换后自下一条消息起生效'), findsOneWidget);
    // 目录来自 CatalogItem.models（静态），opus 在列
    expect(find.text('opus'), findsOneWidget);
    await tester.tap(find.text('opus'));
    await tester.pumpAndSettle();
    final app = ProviderScope.containerOf(
      tester.element(find.byType(TitleBar)),
    ).read(appStateProvider.notifier) as FakeTitleBarApp;
    expect(app.configured, ['opus']);
    expect(find.text('opus'), findsOneWidget);
  });
  testWidgets('操作菜单：重命名 / 详情 / 删除三项分别走对应流程', (tester) async {
    final app = FakeTitleBarApp();
    await pumpTitleBar(tester, width: 1400, app: app);
    await tester.tap(find.byTooltip('对话操作'));
    await tester.pumpAndSettle();
    expect(find.text('重命名'), findsOneWidget);
    expect(find.text('详情'), findsOneWidget);
    expect(find.text('删除对话'), findsOneWidget);

    await tester.tap(find.text('重命名'));
    await tester.pumpAndSettle();
    expect(find.text('重命名对话'), findsOneWidget);
    await tester.enterText(find.descendant(of: find.byType(AlertDialog), matching: find.byType(TextField)), '新名字');
    await tester.tap(find.text('保存'));
    await tester.pumpAndSettle();
    expect(app.renamed, ['新名字']);

    await tester.tap(find.byTooltip('对话操作'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('详情'));
    await tester.pump();
    // 详情弹窗拉快照走 HTTP（仅 Web）：VM 上内容报错，只断言弹窗路由已推入
    expect(tester.takeException(), isA<UnsupportedError>());
    expect(find.byType(ErrorWidget), findsOneWidget);
    Navigator.of(tester.element(find.byType(TitleBar))).pop();
    await tester.pumpAndSettle();
    expect(find.byType(ErrorWidget), findsNothing);

    await tester.tap(find.byTooltip('对话操作'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('删除对话'));
    await tester.pumpAndSettle();
    expect(find.textContaining('确定删除「修一个 bug」'), findsOneWidget);
    await tester.tap(find.widgetWithText(FilledButton, '删除'));
    await tester.pumpAndSettle();
    expect(app.deleted, ['c1']);
    // 删除后选中态回落到同机器人其余对话里最近的
    expect(tester.widget<Text>(titleText()).data, 'ACP 对话');
  });
  testWidgets('详情面板开关：默认展开，开着且放得下时停靠不显开关，关掉后开关可重开；窄屏开关置灰并说明原因', (tester) async {
    final fits = detailPanelMinWidth + railWidth + 1;
    await pumpTitleBar(tester, width: fits);
    // 默认展开且放得下：面板停靠，标题栏右段是面板头部而不是开关
    expect(find.byTooltip('对话详情面板'), findsNothing);
    expect(find.byTooltip('关闭详情面板'), findsOneWidget);
    final container = ProviderScope.containerOf(tester.element(find.byType(TitleBar)));
    container.read(detailPanelProvider.notifier).toggle();
    await tester.pumpAndSettle();
    expect(find.byTooltip('对话详情面板'), findsOneWidget);
    expect(readPref('fleet.detailPanelOpen'), '0');
    await tester.tap(find.byTooltip('对话详情面板'));
    await tester.pumpAndSettle();
    expect(find.byTooltip('对话详情面板'), findsNothing);
    expect(readPref('fleet.detailPanelOpen'), '1');

    // 窄屏：默认展开也放不下 → 开关在但置灰，点了不翻转
    await pumpTitleBar(tester, width: fits - 1);
    expect(find.byTooltip('窗口太窄，对话详情面板已隐藏'), findsOneWidget);
    await tester.tap(find.byTooltip('窗口太窄，对话详情面板已隐藏'));
    await tester.pumpAndSettle();
    expect(readPref('fleet.detailPanelOpen'), '1');
    expect(find.byTooltip('关闭详情面板'), findsNothing);
  });
  testWidgets('没有选中机器人时标题为空、无状态点、无操作菜单，[+] 仍在', (tester) async {
    final app = FakeTitleBarApp();
    await pumpTitleBar(tester, width: 1400, app: app);
    app.setConversations(const []);
    final container = ProviderScope.containerOf(tester.element(find.byType(TitleBar)));
    container.read(sessionSelectionProvider.notifier).selectWorkspace('gone');
    await tester.pumpAndSettle();
    // 有机器人（w1 仍是首个）→ 机器人名
    expect(tester.widget<Text>(titleText()).data, 'alpha');
    expect(find.descendant(of: find.byKey(const Key('session-title')), matching: find.byType(StatusDot)), findsNothing);
    expect(find.byTooltip('对话操作'), findsNothing);
    expect(find.byTooltip('新建对话'), findsOneWidget);
  });
  testWidgets('侧栏收起时隐藏应用名；设置页标题「设置」无 [+] 无操作', (tester) async {
    writePref('fleet.sidebarCollapsed', '1');
    await pumpTitleBar(tester, width: 1400);
    expect(find.text('dsh-fleet'), findsNothing);
    expect(find.byTooltip('收起侧栏'), findsNothing);
    expect(find.byTooltip('展开侧栏'), findsOneWidget);
    writePref('fleet.sidebarCollapsed', '0');

    await pumpTitleBar(tester, width: 1400);
    final container = ProviderScope.containerOf(tester.element(find.byType(TitleBar)));
    container.read(shellPageProvider.notifier).select(ShellPage.settings);
    await tester.pumpAndSettle();
    expect(tester.widget<Text>(titleText()).data, '设置');
    expect(find.byTooltip('新建对话'), findsNothing);
    expect(find.byTooltip('对话操作'), findsNothing);
  });
}
