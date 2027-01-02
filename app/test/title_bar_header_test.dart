import 'package:fleet/client/dto_file_tree.dart';
import 'package:fleet/client/prefs.dart';
import 'package:fleet/state/file_preview.dart';
import 'package:fleet/state/shell_nav.dart';
import 'package:fleet/ui/agents/detail/detail_panel_frame.dart' show DetailPanelHeader;
import 'package:fleet/ui/shell/app_rail.dart' show railWidth;
import 'package:fleet/ui/shell/columns.dart' show detailPanelMinWidth;
import 'package:fleet/ui/shell/sidebar_frame.dart' show agentsSidebarWidth, botColumnWidth;
import 'package:fleet/ui/shell/title_bar.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'title_bar_fixture.dart';

// 面板默认展开且 1400 宽下停靠，标题栏里有两道分隔线：左列与内容区之间、内容区与面板头部之间
Finder dividers() => find.descendant(of: find.byType(TitleBar), matching: find.byType(VerticalDivider));

void main() {
  testWidgets('三段式头部：应用名在左段，标题胶囊起于内容区左缘，左列与内容标题栏之间有贯穿头部的分隔线', (tester) async {
    // 会话列默认收起：左段 = 图标栏 + 分隔线 + 机器人列
    writePref('fleet.conversationColumnCollapsed', '1');
    writePref('fleet.sidebarCollapsed', '0');
    final collapsedEdge = railWidth + 1 + botColumnWidth;
    await pumpTitleBar(tester, width: 1400);
    expect(tester.getRect(find.text('dsh-fleet')).right, lessThan(collapsedEdge));
    expect(tester.getRect(find.byKey(const Key('session-title'))).left, collapsedEdge + 1 + 8);
    final divider = tester.getRect(dividers().first);
    expect(divider.left, collapsedEdge);
    expect(divider.top, 0);
    expect(divider.height, titleBarHeight);
    // 开合钮与图标栏按钮同一条中轴，并与标题胶囊同一水平中线
    expect(tester.getCenter(find.byTooltip('收起侧栏')).dx, railWidth / 2);
    expect(tester.getCenter(find.byTooltip('收起侧栏')).dy, tester.getCenter(find.byKey(const Key('session-title'))).dy);

    // 展开会话列：左段 = 图标栏 + 分隔线 + 两列侧栏
    writePref('fleet.conversationColumnCollapsed', '0');
    await pumpTitleBar(tester, width: 1400);
    final expandedEdge = railWidth + 1 + agentsSidebarWidth(false);
    expect(tester.getRect(find.byKey(const Key('session-title'))).left, expandedEdge + 1 + 8);
    expect(tester.getRect(dividers().first).left, expandedEdge);

    // 侧栏收起：左段缩成图标栏宽，标题胶囊让到开合钮右侧
    writePref('fleet.sidebarCollapsed', '1');
    await pumpTitleBar(tester, width: 1400);
    expect(tester.getRect(find.byKey(const Key('session-title'))).left, railWidth + 1 + 8);
    expect(tester.getRect(dividers().first).left, railWidth);
    writePref('fleet.sidebarCollapsed', '0');
  });

  testWidgets('面板默认展开并停靠：标题栏右段是面板头部，关闭钮贴窗口右上角且与开合钮同行，右侧动作止于面板分隔线', (tester) async {
    final width = detailPanelMinWidth + railWidth + 1;
    await pumpTitleBar(tester, width: width);
    expect(find.text('对话详情'), findsOneWidget);
    // 页面区 1100 宽 → 面板 330：头部左缘与 agents_page 里面板的左缘同 x，分隔线在其左
    final header = tester.getRect(find.byType(DetailPanelHeader));
    expect(header.left, width - 330);
    expect(header.width, 330);
    expect(header.top, 0);
    expect(tester.getRect(dividers().last).left, width - 1 - 330);
    final close = tester.getRect(find.byTooltip('关闭详情面板'));
    expect(close.right, width - 6);
    expect(close.center.dy, tester.getCenter(find.byTooltip('收起侧栏')).dy);
    expect(find.byTooltip('对话详情面板'), findsNothing);
    expect(tester.getRect(find.byTooltip('对话操作')).right, lessThanOrEqualTo(width - 331));

    await tester.tap(find.byTooltip('关闭详情面板'));
    await tester.pumpAndSettle();
    expect(find.text('对话详情'), findsNothing);
    expect(find.byTooltip('对话详情面板'), findsOneWidget);
    expect(readPref('fleet.detailPanelOpen'), '0');

    // 关过之后跨刷新记住；再点开关恢复
    await pumpTitleBar(tester, width: width);
    expect(find.text('对话详情'), findsNothing);
    await tester.tap(find.byTooltip('对话详情面板'));
    await tester.pumpAndSettle();
    expect(find.text('对话详情'), findsOneWidget);
    expect(readPref('fleet.detailPanelOpen'), '1');
  });

  testWidgets('面板开着时切到设置页不画面板头部，回工作台恢复', (tester) async {
    final width = detailPanelMinWidth + railWidth + 1;
    await pumpTitleBar(tester, width: width);
    final container = ProviderScope.containerOf(tester.element(find.byType(TitleBar)));
    container.read(shellPageProvider.notifier).select(ShellPage.settings);
    await tester.pumpAndSettle();
    expect(find.text('对话详情'), findsNothing);
    expect(find.byTooltip('关闭详情面板'), findsNothing);
    expect(dividers(), findsOneWidget);

    container.read(shellPageProvider.notifier).select(ShellPage.agents);
    await tester.pumpAndSettle();
    expect(find.text('对话详情'), findsOneWidget);
    expect(find.byTooltip('关闭详情面板'), findsOneWidget);
  });

  testWidgets('打开文件预览：文件段插在对话段与面板头部之间，三段与下方列同宽；关掉预览回到两段', (tester) async {
    writePref('fleet.conversationColumnCollapsed', '0');
    writePref('fleet.sidebarCollapsed', '0');
    await pumpTitleBar(
      tester,
      width: 1680,
      overrides: [
        fileContentProvider.overrideWith(
          (ref, path) async =>
              TextFileContent(path: path, name: 'README.md', size: 5, mtime: 0, text: '# 标题', truncated: false),
        ),
      ],
    );
    final container = ProviderScope.containerOf(tester.element(find.byType(TitleBar)));
    container
        .read(filePreviewProvider.notifier)
        .open(workspacePath: '/Users/me/alpha', path: '/Users/me/alpha/README.md');
    await tester.pumpAndSettle();

    // 页面区 1639 − 侧栏（两列展开）466 = 1173：对话 420 ｜ 预览 360 ｜ 面板 391（三列并排时面板先让宽）
    final left = railWidth + 1 + agentsSidebarWidth(false); // 506
    final xs = [
      for (final element in tester.elementList(dividers()))
        tester.getRect(find.byElementPredicate((e) => identical(e, element))).left,
    ];
    expect(xs, [left, left + 1 + 420, left + 1 + 420 + 1 + 360]);
    expect(tester.getRect(find.byKey(const Key('file-preview-title'))).left, left + 1 + 420 + 1 + 8);
    expect(
      find.descendant(of: find.byKey(const Key('file-preview-title')), matching: find.text('README.md')),
      findsOneWidget,
    );
    // 面板头部仍在最右、宽 391
    final header = tester.getRect(find.byType(DetailPanelHeader));
    expect(header.left, left + 1 + 420 + 1 + 360 + 1);
    expect(header.width, 391);
    // 会话标题胶囊起于对话段左缘，操作菜单止于预览段分隔线之前
    expect(tester.getRect(find.byKey(const Key('session-title'))).left, left + 1 + 8);
    expect(tester.getRect(find.byTooltip('对话操作')).right, lessThanOrEqualTo(left + 1 + 420));

    await tester.tap(find.byTooltip('关闭预览'));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('file-preview-title')), findsNothing);
    expect(dividers(), findsNWidgets(2));
  });

  testWidgets('会话列收起时 1366 宽打开文件预览：三列并排也放得下，面板收窄到 342', (tester) async {
    writePref('fleet.conversationColumnCollapsed', '1');
    writePref('fleet.sidebarCollapsed', '0');
    await pumpTitleBar(
      tester,
      width: 1366,
      overrides: [
        fileContentProvider.overrideWith(
          (ref, path) async =>
              TextFileContent(path: path, name: 'README.md', size: 5, mtime: 0, text: '# 标题', truncated: false),
        ),
      ],
    );
    final container = ProviderScope.containerOf(tester.element(find.byType(TitleBar)));
    container
        .read(filePreviewProvider.notifier)
        .open(workspacePath: '/Users/me/alpha', path: '/Users/me/alpha/README.md');
    await tester.pumpAndSettle();
    expect(find.byType(DetailPanelHeader), findsOneWidget);
    // 页面区 1325 − 侧栏（仅机器人列）201 = 1124：对话 420 ｜ 预览 360 ｜ 面板 342
    const left = railWidth + 1 + botColumnWidth; // 241
    final xs = [
      for (final element in tester.elementList(dividers()))
        tester.getRect(find.byElementPredicate((e) => identical(e, element))).left,
    ];
    expect(xs, [left, left + 1 + 420, left + 1 + 420 + 1 + 360]);
    final header = tester.getRect(find.byType(DetailPanelHeader));
    expect(header.left, left + 1 + 420 + 1 + 360 + 1);
    expect(header.width, 342);
    writePref('fleet.conversationColumnCollapsed', '0');
  });

  testWidgets('会话列展开且预览占不下三列时面板隐藏，开关置灰并说明是预览占位', (tester) async {
    writePref('fleet.conversationColumnCollapsed', '0');
    writePref('fleet.sidebarCollapsed', '0');
    await pumpTitleBar(
      tester,
      width: 1366,
      overrides: [
        fileContentProvider.overrideWith(
          (ref, path) async =>
              TextFileContent(path: path, name: 'README.md', size: 5, mtime: 0, text: '# 标题', truncated: false),
        ),
      ],
    );
    final container = ProviderScope.containerOf(tester.element(find.byType(TitleBar)));
    container
        .read(filePreviewProvider.notifier)
        .open(workspacePath: '/Users/me/alpha', path: '/Users/me/alpha/README.md');
    await tester.pumpAndSettle();
    expect(find.byType(DetailPanelHeader), findsNothing);
    expect(find.byTooltip('文件预览打开时放不下对话详情面板，已隐藏'), findsOneWidget);
    // 关掉预览，面板回来
    await tester.tap(find.byTooltip('关闭预览'));
    await tester.pumpAndSettle();
    expect(find.byType(DetailPanelHeader), findsOneWidget);
  });
}
