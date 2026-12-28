import 'package:fleet/client/dto.dart';
import 'package:fleet/ui/agents/workspace_menu.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

const _workspace = WorkspaceRecord(id: 'w1', path: '/Users/me/proj', name: 'myproj', addedAt: '2026-12-28T00:00:00.000Z');

void main() {
  testWidgets('工作区菜单锚定切换行下方，提供「全部对话」、工作区行与添加入口', (tester) async {
    Object? picked = 'sentinel';
    await tester.pumpWidget(ProviderScope(
      child: MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () => showWorkspaceMenu(
                context,
                anchor: const Rect.fromLTWH(20, 20, 240, 36),
                workspaces: const [_workspace],
                conversationCounts: const {'w1': 2},
                selectedId: 'w1',
                onSelect: (id) => picked = id,
                onCreateConversation: (_) {},
                onAddWorkspace: () {},
              ),
              child: const Text('open'),
            ),
          ),
        ),
      ),
    ));
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    expect(find.text('全部对话'), findsOneWidget);
    expect(find.text('myproj'), findsOneWidget);
    expect(find.text('添加工作区'), findsOneWidget);
    final menuRect = tester.getRect(find.byType(WorkspaceMenu));
    expect(menuRect.top, closeTo(60, 1));
    expect(menuRect.left, closeTo(20, 1));
    expect(menuRect.width, closeTo(240, 1));

    await tester.tap(find.text('全部对话'));
    await tester.pumpAndSettle();
    expect(picked, isNull);
    expect(find.byType(WorkspaceMenu), findsNothing);
  });
}
