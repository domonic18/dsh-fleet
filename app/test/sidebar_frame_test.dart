import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:fleet/state/shell_nav.dart';
import 'package:fleet/ui/shell/sidebar_frame.dart';

void main() {
  testWidgets('侧栏：底部齿轮是唯一设置入口，新建对话回对话页并触发请求', (tester) async {
    await tester.pumpWidget(ProviderScope(
      child: MaterialApp(home: Scaffold(body: WorkbenchSidebar(child: SizedBox(height: 100)))),
    ));
    final container = ProviderScope.containerOf(tester.element(find.byType(WorkbenchSidebar)));
    expect(container.read(shellPageProvider), shellPageAgents);
    expect(container.read(newChatRequestProvider), (seq: 0, nativeDsh: false));
    expect(find.text('对话'), findsOneWidget);
    expect(find.text('设置'), findsNothing);
    expect(find.text('Agent 配置'), findsNothing);
    expect(find.text('模型配置'), findsNothing);

    await tester.tap(find.byTooltip('设置'));
    expect(container.read(shellPageProvider), shellPageSettings);

    await tester.tap(find.text('对话'));
    expect(container.read(shellPageProvider), shellPageAgents);

    await tester.tap(find.text('新建对话'));
    expect(container.read(shellPageProvider), shellPageAgents);
    expect(container.read(newChatRequestProvider), (seq: 1, nativeDsh: false));
  });
}
