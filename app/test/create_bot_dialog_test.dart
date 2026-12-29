import 'package:fleet/client/dto.dart';
import 'package:fleet/state/app_state.dart';
import 'package:fleet/ui/agents/dialogs.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  testWidgets('创建机器人对话框：浏览子目录并提交名称与路径', (tester) async {
    CreateBotRequest? result;
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          fsListProvider.overrideWith((ref, path) async {
            if (path == '/Users/me') {
              return const DirListing(
                path: '/Users/me',
                parent: '/Users',
                dirs: [DirEntry(name: 'proj', path: '/Users/me/proj')],
              );
            }
            return DirListing(path: path, parent: '/Users/me', dirs: const []);
          }),
        ],
        child: MaterialApp(
          home: Builder(
            builder: (context) => TextButton(
              onPressed: () async {
                result = await showCreateBotDialog(context, '/Users/me');
              },
              child: const Text('open'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    expect(find.text('创建机器人'), findsOneWidget);
    expect(find.text('机器人名称（可选）'), findsOneWidget);
    expect(tester.widget<TextField>(find.byType(TextField).last).controller?.text, '/Users/me');

    await tester.enterText(find.byType(TextField).first, '我的机器人');
    await tester.tap(find.byKey(const ValueKey('bot-avatar-icon-rocket')));
    await tester.tap(find.byKey(const ValueKey('bot-avatar-color-#f97316')));
    await tester.tap(find.text('proj'));
    await tester.pumpAndSettle();
    expect(tester.widget<TextField>(find.byType(TextField).last).controller?.text, '/Users/me/proj');

    await tester.tap(find.text('创建'));
    await tester.pumpAndSettle();
    expect(result?.path, '/Users/me/proj');
    expect(result?.name, '我的机器人');
    expect(result?.avatarIcon, 'rocket');
    expect(result?.avatarColor, '#f97316');
  });

  testWidgets('创建机器人对话框：名称留空提交 null（用目录名）', (tester) async {
    CreateBotRequest? result;
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          fsListProvider.overrideWith((ref, path) async => DirListing(path: '/Users/me', parent: '/Users', dirs: const [])),
        ],
        child: MaterialApp(
          home: Builder(
            builder: (context) => TextButton(
              onPressed: () async {
                result = await showCreateBotDialog(context, '/Users/me');
              },
              child: const Text('open'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).first, '   ');
    await tester.tap(find.text('创建'));
    await tester.pumpAndSettle();
    expect(result?.path, '/Users/me');
    expect(result?.name, isNull);
    expect(result?.avatarIcon, isNull);
    expect(result?.avatarColor, isNull);
  });

  testWidgets('移除机器人先确认：文案点明工作区对话一并删除', (tester) async {
    bool? result;
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () async {
              result = await confirmRemoveBot(
                context,
                const WorkspaceRecord(id: 'w1', path: '/Users/me/proj', name: 'myproj', addedAt: '2026-12-01T00:00:00.000Z'),
              );
            },
            child: const Text('open'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    expect(find.text('移除机器人'), findsOneWidget);
    expect(find.text('确定移除「myproj」？该机器人工作区下的对话将一并删除。'), findsOneWidget);
    await tester.tap(find.text('移除'));
    await tester.pumpAndSettle();
    expect(result, isTrue);
  });
}
