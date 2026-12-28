import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:fleet/state/shell_nav.dart';
import 'package:fleet/ui/shell/sidebar_frame.dart';

void main() {
  testWidgets('侧栏：新建对话触发请求并回对话页，配置导航与底部齿轮切换 shellPageProvider', (tester) async {
    await tester.pumpWidget(ProviderScope(
      child: MaterialApp(home: Scaffold(body: WorkbenchSidebar(child: SizedBox(height: 100)))),
    ));
    final container = ProviderScope.containerOf(tester.element(find.byType(WorkbenchSidebar)));
    expect(container.read(shellPageProvider), shellPageAgents);
    expect(container.read(newChatRequestProvider), 0);

    await tester.tap(find.text('Agent 配置'));
    expect(container.read(shellPageProvider), shellPageAgentConfig);

    await tester.tap(find.text('模型配置'));
    expect(container.read(shellPageProvider), shellPageModelConfig);

    await tester.tap(find.byTooltip('设置'));
    expect(container.read(shellPageProvider), shellPageSettings);

    await tester.tap(find.text('新建对话'));
    expect(container.read(shellPageProvider), shellPageAgents);
    expect(container.read(newChatRequestProvider), 1);
  });
}
