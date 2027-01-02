import 'package:fleet/state/session_selection.dart';
import 'package:fleet/ui/agents/list/bot_row.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'agents_sidebar_fixture.dart';

void main() {
  testWidgets('设备分组：有远程设备时渲染分组头，离线组置灰不可点，顶部添加钮回传 null', (tester) async {
    final added = <String?>[];
    final container = await pumpSidebar(
      tester,
      workspaces: const [bot, remoteBot, offlineBot],
      conversations: const [],
      dshSessions: const [],
      devices: devices,
      onAddBot: added.add,
    );
    expect(find.text('这台电脑'), findsOneWidget);
    expect(find.text('GPU 盒子 · SSH'), findsOneWidget);
    expect(find.text('旧机器 · SSH'), findsOneWidget);
    expect(inBots('gamma'), findsOneWidget);

    await tester.tap(find.byTooltip('创建机器人'));
    expect(added, [null]);

    // 离线设备机器人置灰不可选；在线的照常
    final offlineRow = tester.widget<BotRow>(find.ancestor(of: inBots('delta'), matching: find.byType(BotRow)));
    expect(
      tester
          .widget<Opacity>(find.ancestor(of: find.byWidget(offlineRow), matching: find.byType(Opacity)).first)
          .opacity,
      0.45,
    );
    await tester.tap(inBots('delta'), warnIfMissed: false);
    expect(container.read(sessionSelectionProvider), isNot(const BotSelection('w4')));
    await tester.tap(inBots('gamma'));
    expect(container.read(sessionSelectionProvider), const BotSelection('w3'));
  });

  testWidgets('设备分组菜单：「在此设备添加机器人」回传 deviceId；离线设备该项禁用', (tester) async {
    final added = <String?>[];
    await pumpSidebar(
      tester,
      workspaces: const [bot, remoteBot, offlineBot],
      conversations: const [],
      dshSessions: const [],
      devices: devices,
      onAddBot: added.add,
    );
    await tester.tap(
      find.descendant(
        of: find.ancestor(of: find.text('GPU 盒子 · SSH'), matching: find.byType(Row)).first,
        matching: find.byTooltip('设备操作'),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('在此设备添加机器人'));
    await tester.pumpAndSettle();
    expect(added, ['dev1']);

    await tester.tap(
      find.descendant(
        of: find.ancestor(of: find.text('旧机器 · SSH'), matching: find.byType(Row)).first,
        matching: find.byTooltip('设备操作'),
      ),
    );
    await tester.pumpAndSettle();
    expect(
      tester.widget<PopupMenuItem<String>>(find.widgetWithText(PopupMenuItem<String>, '在此设备添加机器人')).enabled,
      isFalse,
    );
  });
}
