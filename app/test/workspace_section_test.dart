import 'package:fleet/client/dto.dart';
import 'package:fleet/ui/agents/workspace_section.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

const _workspaces = [
  WorkspaceRecord(id: 'w1', path: '/Users/me/myproj', name: 'myproj', addedAt: '2026-12-28T01:00:00.000Z', pinned: true),
  WorkspaceRecord(id: 'w2', path: '/Users/me/docs', name: 'docs', addedAt: '2026-12-28T01:00:00.000Z', group: '资料'),
  WorkspaceRecord(id: 'w3', path: '/Users/me/wiki', name: 'wiki', addedAt: '2026-12-28T01:00:00.000Z', group: '资料'),
];

void main() {
  Future<void> pumpSection(WidgetTester tester, {required List<String?> picked, required List<String> created, VoidCallback? onAdd}) async {
    await tester.pumpWidget(ProviderScope(
      child: MaterialApp(
        home: Scaffold(
          body: SizedBox(
            width: 264,
            height: 600,
            child: WorkspaceSection(
              workspaces: _workspaces,
              conversationCounts: const {'w1': 3, 'w2': 1},
              selectedId: null,
              onSelect: (id) => picked.add(id),
              onCreateConversation: created.add,
              onAddWorkspace: onAdd ?? () {},
            ),
          ),
        ),
      ),
    ));
    await tester.pumpAndSettle();
  }

  testWidgets('常驻列出全部对话与工作区：置顶行、分组头、对话数', (tester) async {
    await pumpSection(tester, picked: [], created: []);
    expect(find.text('工作区'), findsOneWidget);
    expect(find.text('3 个'), findsOneWidget);
    expect(find.text('全部对话'), findsOneWidget);
    expect(find.byIcon(Icons.push_pin_outlined), findsOneWidget);
    expect(find.byIcon(Icons.folder_outlined), findsNWidgets(2));
    expect(find.text('资料'), findsOneWidget);
    expect(find.text('wiki'), findsOneWidget);
    expect(find.text('4'), findsOneWidget);
    expect(find.text('3'), findsOneWidget);
    expect(find.text('1'), findsOneWidget);
  });

  testWidgets('单击行切换工作区；行菜单可在此新建对话；头部可添加与折叠', (tester) async {
    final picked = <String?>[];
    final created = <String>[];
    var added = 0;
    await pumpSection(tester, picked: picked, created: created, onAdd: () => added++);

    await tester.tap(find.text('docs'));
    expect(picked, ['w2']);

    await tester.tap(find.byTooltip('工作区操作').first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('在此新建对话'));
    await tester.pumpAndSettle();
    expect(created, ['w1']);

    await tester.tap(find.byTooltip('添加工作区'));
    expect(added, 1);

    await tester.tap(find.byTooltip('折叠工作区'));
    await tester.pump();
    expect(find.text('工作区'), findsNothing);
    expect(find.text('wiki'), findsNothing);
    expect(find.byTooltip('展开工作区'), findsOneWidget);

    await tester.tap(find.byTooltip('展开工作区'));
    await tester.pump();
    expect(find.text('wiki'), findsOneWidget);
  });

  testWidgets('工作区超过 4 个：默认前 4 行 + 「显示其余 N 个」，展开后「收起」', (tester) async {
    final many = [
      for (var i = 1; i <= 6; i++)
        WorkspaceRecord(id: 'w$i', path: '/Users/me/p$i', name: 'p$i', addedAt: '2026-12-28T01:00:00.000Z'),
    ];
    await tester.pumpWidget(ProviderScope(
      child: MaterialApp(
        home: Scaffold(
          body: SizedBox(
            width: 264,
            height: 600,
            child: WorkspaceSection(
              workspaces: many,
              conversationCounts: const {},
              selectedId: null,
              onSelect: (_) {},
              onCreateConversation: (_) {},
              onAddWorkspace: () {},
            ),
          ),
        ),
      ),
    ));
    await tester.pumpAndSettle();
    expect(find.text('p4'), findsOneWidget);
    expect(find.text('p5'), findsNothing);
    expect(find.text('显示其余 2 个'), findsOneWidget);

    await tester.tap(find.text('显示其余 2 个'));
    await tester.pumpAndSettle();
    expect(find.text('p5'), findsOneWidget);
    expect(find.text('p6'), findsOneWidget);
    expect(find.text('显示其余 2 个'), findsNothing);
    expect(find.text('收起'), findsOneWidget);

    await tester.tap(find.text('收起'));
    await tester.pumpAndSettle();
    expect(find.text('p5'), findsNothing);
    expect(find.text('显示其余 2 个'), findsOneWidget);
  });
}
