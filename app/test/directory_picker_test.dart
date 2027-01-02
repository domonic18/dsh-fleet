import 'package:fleet/client/dto_file_tree.dart';
import 'package:fleet/state/file_tree.dart';
import 'package:fleet/ui/agents/create/directory_picker.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void _tallViewport(WidgetTester tester) {
  tester.view.physicalSize = const Size(1000, 1000);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);
}

String? _result;

Future<void> _openPicker(WidgetTester tester, {String initialPath = '', List<String> recentPaths = const []}) async {
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        fsListProvider.overrideWith((ref, query) async {
          final path = query.path;
          switch (path) {
            case '/Users/me':
              return const DirListing(
                path: '/Users/me',
                parent: '/Users',
                dirs: [
                  DirEntry(name: 'proj', path: '/Users/me/proj'),
                  DirEntry(name: 'docs', path: '/Users/me/docs'),
                ],
              );
            case '/Users/me/proj':
              return const DirListing(path: '/Users/me/proj', parent: '/Users/me', dirs: []);
            case '/Users':
              return const DirListing(
                path: '/Users',
                parent: '/',
                dirs: [DirEntry(name: 'me', path: '/Users/me')],
              );
            default:
              throw Exception('路径不存在或无法访问');
          }
        }),
      ],
      child: MaterialApp(
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () async {
              _result = await showDirectoryPickerDialog(
                context,
                home: '/Users/me',
                initialPath: initialPath,
                recentPaths: recentPaths,
              );
            },
            child: const Text('open'),
          ),
        ),
      ),
    ),
  );
  await tester.tap(find.text('open'));
  await tester.pumpAndSettle();
}

void main() {
  setUp(() => _result = null);

  testWidgets('目录选择弹窗：快捷位置、上级浏览、选择当前目录返回路径', (tester) async {
    _tallViewport(tester);
    await _openPicker(tester, recentPaths: const ['/Users/me/work', '/Users/me']);
    expect(find.text('选择工作目录'), findsOneWidget);
    expect(find.text('主目录'), findsOneWidget);
    expect(find.text('~/work'), findsOneWidget);
    expect(find.text('proj'), findsOneWidget);
    expect(find.text('/Users/me'), findsWidgets);

    await tester.tap(find.text('上级'));
    await tester.pumpAndSettle();
    expect(find.text('me'), findsOneWidget);

    await tester.tap(find.text('me'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('proj'));
    await tester.pumpAndSettle();
    expect(find.text('没有子目录'), findsOneWidget);

    await tester.tap(find.text('选择此目录'));
    await tester.pumpAndSettle();
    expect(_result, '/Users/me/proj');
  });

  testWidgets('目录选择弹窗：路径栏手动输入可前往，失败提示并可重试或点主目录恢复', (tester) async {
    _tallViewport(tester);
    await _openPicker(tester, initialPath: '/no/such/dir');
    expect(find.textContaining('目录读取失败：'), findsOneWidget);
    final confirm = tester.widget<FilledButton>(find.widgetWithText(FilledButton, '选择此目录'));
    expect(confirm.onPressed, isNull);

    await tester.enterText(find.byType(TextField), '/Users/me/proj');
    await tester.tap(find.byTooltip('前往'));
    await tester.pumpAndSettle();
    expect(find.textContaining('目录读取失败：'), findsNothing);
    expect(find.text('没有子目录'), findsOneWidget);

    await tester.tap(find.text('主目录'));
    await tester.pumpAndSettle();
    expect(find.text('docs'), findsOneWidget);

    await tester.tap(find.text('选择此目录'));
    await tester.pumpAndSettle();
    expect(_result, '/Users/me');
  });

  testWidgets('目录选择弹窗：取消返回 null', (tester) async {
    _tallViewport(tester);
    await _openPicker(tester);
    await tester.tap(find.text('取消'));
    await tester.pumpAndSettle();
    expect(_result, isNull);
  });
}
