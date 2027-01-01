import 'package:fleet/client/prefs.dart';
import 'package:fleet/ui/common/panel_toggle.dart';
import 'package:fleet/ui/shell/sidebar_frame.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

Color _painterColor(WidgetTester tester, int index) =>
    (tester
                .widgetList<CustomPaint>(
                  find.byWidgetPredicate((widget) => widget is CustomPaint && widget.painter is PanelIconPainter),
                )
                .elementAt(index)
                .painter
            as PanelIconPainter)
        .color;

Finder _panelPaints() =>
    find.byWidgetPredicate((widget) => widget is CustomPaint && widget.painter is PanelIconPainter);

void main() {
  testWidgets('PanelToggleButton：16px PanelIcon 带侧向、tooltip、点击回调；hover 提亮前景', (tester) async {
    var taps = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Center(
            child: PanelToggleButton(side: PanelSide.right, tooltip: '关闭详情面板', onPressed: () => taps++),
          ),
        ),
      ),
    );
    expect(tester.widget<PanelIcon>(find.byType(PanelIcon)).side, PanelSide.right);
    expect(tester.getSize(find.byType(PanelIcon)), const Size(16, 16));
    final scheme = Theme.of(tester.element(find.byType(Scaffold))).colorScheme;
    final foreground = tester.widget<IconButton>(find.byType(IconButton)).style!.foregroundColor!;
    expect(foreground.resolve({})!.toARGB32(), scheme.onSurfaceVariant.toARGB32());
    expect(foreground.resolve({WidgetState.hovered})!.toARGB32(), scheme.onSurface.toARGB32());

    await tester.tap(find.byTooltip('关闭详情面板'));
    expect(taps, 1);
  });

  testWidgets('PanelIcon 跟随 IconTheme 颜色（按钮前景由 IconTheme 传入）；左右两种 painter 互斥重绘', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Row(
            children: const [
              IconTheme(
                data: IconThemeData(color: Color(0xFFABCDEF)),
                child: PanelIcon(side: PanelSide.left),
              ),
              PanelIcon(side: PanelSide.right),
            ],
          ),
        ),
      ),
    );
    expect(_panelPaints(), findsNWidgets(2));
    expect(_painterColor(tester, 0), const Color(0xFFABCDEF));
    final themeContext = tester.element(find.byType(Scaffold));
    expect(
      _painterColor(tester, 1),
      Theme.of(themeContext).iconTheme.color ?? Theme.of(themeContext).colorScheme.onSurfaceVariant,
    );

    final theme = Theme.of(themeContext);
    final painter = PanelIconPainter(side: PanelSide.left, color: theme.colorScheme.onSurface);
    expect(painter.shouldRepaint(PanelIconPainter(side: PanelSide.right, color: theme.colorScheme.onSurface)), isTrue);
    expect(painter.shouldRepaint(PanelIconPainter(side: PanelSide.left, color: theme.colorScheme.outline)), isTrue);
    expect(painter.shouldRepaint(painter), isFalse);
  });

  testWidgets('SidebarToggleButton：左侧图形，点按翻转持久化偏好，tooltip 随收起态切换', (tester) async {
    writePref('fleet.sidebarCollapsed', '0');
    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          home: Scaffold(
            body: Row(
              children: const [
                SidebarToggleButton(),
                Expanded(child: Text('内容')),
              ],
            ),
          ),
        ),
      ),
    );
    expect(find.byTooltip('收起侧栏'), findsOneWidget);
    expect(tester.widget<PanelIcon>(find.byType(PanelIcon)).side, PanelSide.left);

    await tester.tap(find.byTooltip('收起侧栏'));
    await tester.pump();
    expect(readPref('fleet.sidebarCollapsed'), '1');
    expect(find.byTooltip('展开侧栏'), findsOneWidget);
    // 收起态只是偏好：按钮本身不随之外浮，常驻标题栏
    expect(find.byType(SidebarToggleButton), findsOneWidget);
    expect(find.text('内容'), findsOneWidget);

    await tester.tap(find.byTooltip('展开侧栏'));
    await tester.pump();
    expect(readPref('fleet.sidebarCollapsed'), '0');
    expect(find.byTooltip('收起侧栏'), findsOneWidget);
  });
}
