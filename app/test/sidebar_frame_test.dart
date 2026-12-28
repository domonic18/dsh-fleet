import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:fleet/state/shell_nav.dart';
import 'package:fleet/ui/shell/sidebar_frame.dart';

void main() {
  testWidgets('侧栏主导航切换 shellPageProvider，底部齿轮进设置', (tester) async {
    await tester.pumpWidget(ProviderScope(
      child: MaterialApp(home: Scaffold(body: WorkbenchSidebar(child: SizedBox(height: 100)))),
    ));
    final container = ProviderScope.containerOf(tester.element(find.byType(WorkbenchSidebar)));
    expect(container.read(shellPageProvider), shellPageAgents);

    await tester.tap(find.text('原生会话'));
    expect(container.read(shellPageProvider), shellPageDsh);

    await tester.tap(find.byTooltip('设置'));
    expect(container.read(shellPageProvider), shellPageSettings);

    await tester.tap(find.text('对话'));
    expect(container.read(shellPageProvider), shellPageAgents);
  });
}
