import 'package:fleet/client/dto.dart';
import 'package:fleet/client/dto_file_tree.dart';
import 'package:fleet/state/file_tree.dart';
import 'package:fleet/ui/agents/dialogs.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void _tallViewport(WidgetTester tester) {
  tester.view.physicalSize = const Size(1000, 1000);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);
}

ProviderScope _scope({String? deviceId, String? deviceName}) => ProviderScope(
  overrides: [
    fsListProvider.overrideWith((ref, query) async {
      final path = query.path;
      if (path == '/srv/proj') {
        return const DirListing(path: '/srv/proj', parent: '/srv', dirs: []);
      }
      if (path == '/srv') {
        return const DirListing(
          path: '/srv',
          parent: '/',
          dirs: [DirEntry(name: 'proj', path: '/srv/proj')],
        );
      }
      if (path == '/Users/me') {
        return const DirListing(
          path: '/Users/me',
          parent: '/Users',
          dirs: [DirEntry(name: 'proj', path: '/Users/me/proj')],
        );
      }
      if (path == '/Users/me/proj') {
        return const DirListing(path: '/Users/me/proj', parent: '/Users/me', dirs: []);
      }
      throw Exception('路径不存在或无法访问');
    }),
  ],
  child: MaterialApp(
    home: Builder(
      builder: (context) => TextButton(
        onPressed: () async {
          _result = await showCreateBotDialog(
            context,
            deviceName == null ? '/Users/me' : '/srv',
            recentPaths: const ['/Users/me/other'],
            deviceId: deviceId,
            deviceName: deviceName,
          );
        },
        child: const Text('open'),
      ),
    ),
  ),
);

CreateBotRequest? _result;

void main() {
  setUp(() => _result = null);

  testWidgets('创建机器人对话框：名称/头像 + 点选目录按钮进目录选择弹窗再回填', (tester) async {
    _tallViewport(tester);
    await tester.pumpWidget(_scope());
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    expect(find.text('创建机器人'), findsOneWidget);
    expect(find.text('机器人名称（可选）'), findsOneWidget);
    expect(tester.widget<TextField>(find.byType(TextField).last).controller?.text, '/Users/me');
    expect(find.text('/Users/me/proj'), findsNothing);

    await tester.enterText(find.byType(TextField).first, '我的机器人');
    await tester.tap(find.byKey(const ValueKey('bot-avatar-icon-rocket')));
    await tester.tap(find.byKey(const ValueKey('bot-avatar-color-#f97316')));

    await tester.tap(find.byTooltip('选择目录'));
    await tester.pumpAndSettle();
    expect(find.text('选择工作目录'), findsOneWidget);
    expect(find.text('proj'), findsOneWidget);
    expect(find.text('~/other'), findsOneWidget);

    await tester.tap(find.text('proj'));
    await tester.pumpAndSettle();
    expect(find.text('没有子目录'), findsOneWidget);

    await tester.tap(find.text('选择此目录'));
    await tester.pumpAndSettle();
    expect(find.text('选择工作目录'), findsNothing);
    expect(tester.widget<TextField>(find.byType(TextField).last).controller?.text, '/Users/me/proj');

    await tester.tap(find.text('创建'));
    await tester.pumpAndSettle();
    expect(_result?.path, '/Users/me/proj');
    expect(_result?.name, '我的机器人');
    expect(_result?.avatarIcon, 'rocket');
    expect(_result?.avatarColor, '#f97316');
  });

  testWidgets('创建机器人对话框：工作目录可手动输入，名称留空提交 null（用目录名）', (tester) async {
    _tallViewport(tester);
    await tester.pumpWidget(_scope());
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).first, '   ');
    await tester.enterText(find.byType(TextField).last, '/Users/me/manual');
    await tester.tap(find.text('创建'));
    await tester.pumpAndSettle();
    expect(_result?.path, '/Users/me/manual');
    expect(_result?.name, isNull);
    expect(_result?.avatarIcon, isNull);
    expect(_result?.avatarColor, isNull);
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
                const WorkspaceRecord(
                  id: 'w1',
                  path: '/Users/me/proj',
                  name: 'myproj',
                  addedAt: '2026-12-01T00:00:00.000Z',
                ),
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

  testWidgets('远程设备创建：默认目录为远端工作目录，目录选择走远端 fs/list', (tester) async {
    _tallViewport(tester);
    await tester.pumpWidget(_scope(deviceId: 'dev1', deviceName: 'GPU 盒子'));
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    expect(tester.widget<TextField>(find.byType(TextField).last).controller?.text, '/srv');

    await tester.tap(find.byTooltip('选择目录'));
    await tester.pumpAndSettle();
    expect(find.text('选择工作目录 · GPU 盒子'), findsOneWidget);
    expect(find.text('默认目录'), findsOneWidget);
    expect(find.text('proj'), findsOneWidget);
    await tester.tap(find.text('proj'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('选择此目录'));
    await tester.pumpAndSettle();
    expect(tester.widget<TextField>(find.byType(TextField).last).controller?.text, '/srv/proj');
  });
}
