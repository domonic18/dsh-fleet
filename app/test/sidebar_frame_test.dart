import 'package:fleet/client/prefs.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:fleet/state/shell_nav.dart';
import 'package:fleet/ui/shell/sidebar_frame.dart';

void main() {
  testWidgets('侧栏：「消息」页头 + 创建机器人 + 底部齿轮是唯一设置入口', (tester) async {
    var added = 0;
    await tester.pumpWidget(ProviderScope(
      child: MaterialApp(
        home: Scaffold(
          body: WorkbenchSidebar(onAddBot: () => added++, child: const SizedBox(height: 100)),
        ),
      ),
    ));
    final container = ProviderScope.containerOf(tester.element(find.byType(WorkbenchSidebar)));
    expect(container.read(shellPageProvider), shellPageAgents);
    expect(find.text('消息'), findsOneWidget);
    expect(find.text('设置'), findsNothing);
    expect(find.text('Agent 配置'), findsNothing);
    expect(find.text('模型配置'), findsNothing);

    await tester.tap(find.byTooltip('创建机器人'));
    expect(added, 1);
    expect(container.read(shellPageProvider), shellPageAgents);

    await tester.tap(find.byTooltip('设置'));
    expect(container.read(shellPageProvider), shellPageSettings);
  });

  testWidgets('侧栏底部：开合按钮在齿轮左侧，点按翻转持久化的收起偏好', (tester) async {
    writePref('fleet.sidebarCollapsed', '0');
    await tester.pumpWidget(ProviderScope(
      child: MaterialApp(
        home: Scaffold(
          body: WorkbenchSidebar(onAddBot: () {}, child: const SizedBox(height: 100)),
        ),
      ),
    ));
    expect(find.byTooltip('收起侧栏'), findsOneWidget);
    expect(
      tester.getCenter(find.byTooltip('收起侧栏')).dx,
      lessThan(tester.getCenter(find.byTooltip('设置')).dx),
    );

    await tester.tap(find.byTooltip('收起侧栏'));
    await tester.pump();
    expect(readPref('fleet.sidebarCollapsed'), '1');
    expect(find.byTooltip('展开侧栏'), findsOneWidget);
    expect(find.byTooltip('设置'), findsOneWidget);
    writePref('fleet.sidebarCollapsed', '0');
  });
}
