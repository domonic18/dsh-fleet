import 'package:fleet/client/api.dart';
import 'package:fleet/client/dto.dart';
import 'package:fleet/client/dto_file_tree.dart';
import 'package:fleet/state/detail_panel.dart';
import 'package:fleet/state/file_preview.dart';
import 'package:fleet/state/file_tree.dart';
import 'package:fleet/state/timeline.dart';
import 'package:fleet/ui/agents/detail/detail_panel.dart';
import 'package:fleet/ui/agents/diff_card.dart';
import 'package:fleet/ui/agents/files/file_tree_row.dart';
import 'package:fleet/ui/agents/files/file_tree_tab.dart';
import 'package:fleet/ui/theme/fleet_theme.dart';
import 'package:fleet/ui/theme/status_colors.dart';
import 'package:flutter/gestures.dart' show kSecondaryButton;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

String _name(String path) => path.substring(path.lastIndexOf('/') + 1);
FileTreeEntry _dir(String path) => FileTreeEntry(name: _name(path), path: path, kind: 'dir');
FileTreeEntry _file(String path) =>
    FileTreeEntry(name: _name(path), path: path, kind: 'file', size: 5, mtime: 1_700_000_000_000);

typedef _Props = ({int finishedTools, bool running, List<DiffInfo> diffs});

class _Fake {
  _Fake();
  final listings = <String, FileTreeListing>{
    '/w': FileTreeListing(path: '/w', entries: [_dir('/w/src'), _file('/w/a.ts'), _file('/w/.env')], truncated: false),
    '/w/src': FileTreeListing(path: '/w/src', entries: [_file('/w/src/b.ts')], truncated: false),
  };
  GitStatusDto git = const GitRepository(
    root: '/w',
    truncated: false,
    entries: [
      GitStatusEntry(path: 'a.ts', code: 'M'),
      GitStatusEntry(path: 'src/b.ts', code: 'A'),
    ],
  );
  int treeBuilds = 0;
  int gitBuilds = 0;
  FileFindListing? findResult;
  final findCalls = <String>[];

  Future<FileFindListing> find(String root, String query) async {
    findCalls.add(query);
    final result = findResult;
    if (result == null) throw const ApiException(500, '搜索失败');
    return result;
  }

  Future<FileTreeListing> tree(String path) async {
    treeBuilds += 1;
    final listing = listings[path];
    if (listing == null) throw const ApiException(400, '路径不存在或无法访问');
    return listing;
  }

  Future<GitStatusDto> status(String path) async {
    gitBuilds += 1;
    return git;
  }
}

Future<ValueNotifier<_Props>> _mount(WidgetTester tester, _Fake fake, {_Props? initial}) async {
  final props = ValueNotifier<_Props>(initial ?? (finishedTools: 0, running: false, diffs: const []));
  await tester.pumpWidget(
    ProviderScope(
      // 同一测试里二次挂载换 overrides 须换 key，否则容器复用旧 overrides
      key: UniqueKey(),
      overrides: [
        fileTreeProvider.overrideWith((ref, path) => fake.tree(path)),
        gitStatusProvider.overrideWith((ref, path) => fake.status(path)),
        fileFindProvider.overrideWith((ref, args) => fake.find(args.$1, args.$2)),
      ],
      child: MaterialApp(
        theme: fleetTheme(),
        home: Scaffold(
          body: Align(
            alignment: Alignment.topLeft,
            child: SizedBox(
              width: 360,
              height: 600,
              child: ValueListenableBuilder(
                valueListenable: props,
                builder: (context, value, _) => FileTreeTab(
                  rootPath: '/w',
                  diffs: value.diffs,
                  finishedTools: value.finishedTools,
                  running: value.running,
                ),
              ),
            ),
          ),
        ),
      ),
    ),
  );
  await tester.pump();
  return props;
}

Future<void> _settle(WidgetTester tester) async {
  await tester.pump();
  await tester.pump();
}

void main() {
  testWidgets('根名 + git 提示；行按 git 色着色并带字母徽标；点目录展开加载子目录', (tester) async {
    final fake = _Fake();
    await _mount(tester, fake);
    await _settle(tester);
    expect(find.text('w'), findsOneWidget);
    expect(find.text('2 处变更'), findsOneWidget);
    expect(find.text('src'), findsOneWidget);
    expect(find.text('a.ts'), findsOneWidget);
    expect(find.text('.env'), findsOneWidget);
    expect(find.text('M'), findsOneWidget);
    expect(find.text('b.ts'), findsNothing);

    Color? colorOf(String text) => tester.widget<Text>(find.text(text)).style?.color;
    final colors = fleetTheme().extension<AppStatusColors>()!;
    expect(colorOf('a.ts'), colors.gitModified);
    // 目录继承子项的新增标记
    expect(colorOf('src'), colors.gitAdded);
    expect(colorOf('.env'), colors.muted);

    expect(fake.treeBuilds, 1);
    await tester.tap(find.text('src'));
    await _settle(tester);
    expect(fake.treeBuilds, 2);
    expect(find.text('b.ts'), findsOneWidget);
    // src 继承子项的新增 + b.ts 自身的新增
    expect(find.text('A'), findsNWidgets(2));
    await tester.tap(find.text('src'));
    await _settle(tester);
    expect(find.text('b.ts'), findsNothing);
  });

  testWidgets('本会话改动点；左键点文件开预览，右键有改动的文件可看 DiffCard，无改动文件没有该项', (tester) async {
    final fake = _Fake();
    final semantics = tester.ensureSemantics();
    await _mount(
      tester,
      fake,
      initial: (finishedTools: 0, running: false, diffs: const [DiffInfo(path: 'a.ts', oldText: 'a', newText: 'b')]),
    );
    await _settle(tester);
    expect(find.bySemanticsLabel('本会话改动'), findsOneWidget);

    // 左键：在预览列打开，不弹 diff
    await tester.tap(find.text('a.ts'));
    await tester.pumpAndSettle();
    expect(find.byType(DiffCard), findsNothing);
    final container = ProviderScope.containerOf(tester.element(find.byType(FileTreeTab)));
    expect(container.read(filePreviewProvider).path, '/w/a.ts');

    // 右键有改动的文件：菜单里有「查看本会话改动」，点开 DiffCard
    await tester.tap(find.text('a.ts'), buttons: kSecondaryButton);
    await tester.pumpAndSettle();
    expect(find.text('新文件'), findsOneWidget);
    expect(find.text('新建文件夹'), findsOneWidget);
    expect(find.text('重命名'), findsOneWidget);
    expect(find.text('删除'), findsOneWidget);
    expect(find.text('查看本会话改动'), findsOneWidget);
    await tester.tap(find.text('查看本会话改动'));
    await tester.pumpAndSettle();
    expect(find.byType(DiffCard), findsOneWidget);
    expect(find.text('-a'), findsOneWidget);
    expect(find.text('+b'), findsOneWidget);
    await tester.tap(find.text('关闭'));
    await tester.pumpAndSettle();
    expect(find.byType(DiffCard), findsNothing);

    // 右键无改动的文件：菜单里没有「查看本会话改动」
    await tester.tap(find.text('.env'), buttons: kSecondaryButton);
    await tester.pumpAndSettle();
    expect(find.text('重命名'), findsOneWidget);
    expect(find.text('查看本会话改动'), findsNothing);
    await tester.tapAt(const Offset(350, 590));
    await tester.pumpAndSettle();
    expect(find.text('重命名'), findsNothing);
    semantics.dispose();
  });

  testWidgets('过滤：输入文件名后平铺命中，点按开预览并展开所在目录；清空恢复树', (tester) async {
    final fake = _Fake()..findResult = const FileFindListing(paths: ['src/b.ts', 'a.ts'], truncated: false);
    await _mount(tester, fake);
    await _settle(tester);
    await tester.enterText(find.byType(TextField), ' b.ts ');
    await tester.pump(const Duration(milliseconds: 200));
    await _settle(tester);
    expect(fake.findCalls, ['b.ts']);
    expect(find.text('src/b.ts', findRichText: true), findsOneWidget);
    expect(find.text('a.ts', findRichText: true), findsOneWidget);
    // 树收起时过滤结果照样列出（不依赖逐级展开）
    expect(find.text('src'), findsNothing);

    final container = ProviderScope.containerOf(tester.element(find.byType(FileTreeTab)));
    await tester.tap(find.text('src/b.ts', findRichText: true));
    await tester.pump();
    expect(container.read(filePreviewProvider).path, '/w/src/b.ts');

    await tester.tap(find.byTooltip('清除过滤'));
    await tester.pump();
    await _settle(tester);
    expect(find.text('src'), findsOneWidget);
    expect(find.text('b.ts'), findsOneWidget);
  });

  testWidgets('过滤：回车打开第一个命中；失败给原因与重试；没有匹配给空态', (tester) async {
    final fake = _Fake()..findResult = const FileFindListing(paths: ['src/b.ts'], truncated: false);
    await _mount(tester, fake);
    await _settle(tester);
    await tester.enterText(find.byType(TextField), 'b');
    await tester.pump(const Duration(milliseconds: 200));
    await _settle(tester);
    final container = ProviderScope.containerOf(tester.element(find.byType(FileTreeTab)));
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pump();
    expect(container.read(filePreviewProvider).path, '/w/src/b.ts');

    fake.findResult = null;
    await tester.enterText(find.byType(TextField), 'zzz');
    await tester.pump(const Duration(milliseconds: 200));
    await _settle(tester);
    expect(find.text('搜索失败'), findsOneWidget);
    fake.findResult = const FileFindListing(paths: [], truncated: false);
    await tester.tap(find.text('重试'));
    await _settle(tester);
    expect(find.text('空目录'), findsOneWidget);
  });

  testWidgets('新改动落地自动展开所在目录；工具收尾防抖刷新目录与 git 状态', (tester) async {
    final fake = _Fake();
    final props = await _mount(tester, fake);
    await _settle(tester);
    expect(find.text('b.ts'), findsNothing);

    props.value = (
      finishedTools: 0,
      running: false,
      diffs: const [DiffInfo(path: '/w/src/b.ts', oldText: '', newText: 'x')],
    );
    await _settle(tester);
    expect(find.text('b.ts'), findsOneWidget);
    final treeBefore = fake.treeBuilds;
    final gitBefore = fake.gitBuilds;

    props.value = (finishedTools: 1, running: false, diffs: props.value.diffs);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    expect(fake.treeBuilds, treeBefore);
    await tester.pump(const Duration(milliseconds: 100));
    await _settle(tester);
    expect(fake.treeBuilds, greaterThan(treeBefore));
    expect(fake.gitBuilds, greaterThan(gitBefore));

    final gitAgain = fake.gitBuilds;
    await tester.tap(find.byTooltip('刷新'));
    await _settle(tester);
    expect(fake.gitBuilds, greaterThan(gitAgain));
  });

  testWidgets('git 不可用给中文提示，行不着色', (tester) async {
    final fake = _Fake()..git = const GitUnavailable(reason: 'not-repository');
    await _mount(tester, fake);
    await _settle(tester);
    expect(find.text('非 git 仓库'), findsOneWidget);
    expect(find.text('M'), findsNothing);
    expect(tester.widget<Text>(find.text('a.ts')).style?.color, isNull);
    expect(
      find.byWidgetPredicate(
        (widget) => widget is Tooltip && widget.message == '/w/a.ts\n5 B · ${formatFileMtime(1_700_000_000_000)}',
      ),
      findsOneWidget,
    );
  });

  testWidgets('根目录读取失败显示错误与重试，重试后恢复', (tester) async {
    final broken = _Fake()..listings.remove('/w');
    await _mount(tester, broken);
    await _settle(tester);
    expect(find.text('路径不存在或无法访问'), findsOneWidget);
    expect(find.text('加载中…'), findsNothing);
    broken.listings['/w'] = _Fake().listings['/w']!;
    await tester.tap(find.text('重试'));
    await _settle(tester);
    expect(find.text('a.ts'), findsOneWidget);
  });

  testWidgets('DetailPanelBody：有工作目录才给「文件」tab，切进去渲染文件树', (tester) async {
    const conversation = ConversationRecord(
      id: 'c1',
      workspaceId: 'w1',
      agentId: 'claude-code',
      kind: 'claude-code',
      title: '修一个 bug',
      createdAt: '2026-12-28T01:00:00.000Z',
      updatedAt: '2026-12-28T02:00:00.000Z',
      status: ConversationStatus.idle,
    );
    Future<void> pumpPanel(_Fake fake, {String? workspacePath, required DetailTab tab}) async {
      await tester.pumpWidget(
        ProviderScope(
          key: UniqueKey(),
          overrides: [
            fileTreeProvider.overrideWith((ref, path) => fake.tree(path)),
            gitStatusProvider.overrideWith((ref, path) => fake.status(path)),
            fileFindProvider.overrideWith((ref, args) => fake.find(args.$1, args.$2)),
          ],
          child: MaterialApp(
            theme: fleetTheme(),
            home: Scaffold(
              body: SizedBox(
                width: 360,
                height: 600,
                child: DetailPanelBody(
                  conversation: conversation,
                  agent: null,
                  workspaceName: 'demo',
                  workspacePath: workspacePath,
                  entries: const [],
                  conversationRunning: false,
                  tab: tab,
                  onTab: (_) {},
                  onRename: () {},
                ),
              ),
            ),
          ),
        ),
      );
      await _settle(tester);
    }

    final fake = _Fake();
    await pumpPanel(fake, tab: DetailTab.info);
    expect(find.text('文件'), findsNothing);
    await pumpPanel(fake, workspacePath: '/w', tab: DetailTab.info);
    expect(find.text('文件'), findsOneWidget);
    expect(find.text('a.ts'), findsNothing);
    await pumpPanel(fake, workspacePath: '/w', tab: DetailTab.files);
    expect(find.text('a.ts'), findsOneWidget);
    expect(find.text('2 处变更'), findsOneWidget);
  });
}
