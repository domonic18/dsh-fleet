import 'package:fleet/ui/shell/sidebar_frame.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

Widget _host(Widget child) => MaterialApp(
  home: Scaffold(body: Center(child: child)),
);

// 点击区按 Material 默认撑到 48×48，28×28 是视觉尺寸：量 IconButton 里的 Material
Finder _face(Finder button) => find.descendant(of: button, matching: find.byType(Material)).first;

void main() {
  testWidgets('SidePanel：默认 264 宽、可指定宽（机器人列 200）+ surfaceContainerLowest 底色，子内容铺满', (tester) async {
    await tester.pumpWidget(
      _host(
        const SizedBox(
          height: 300,
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              SidePanel(child: Text('内容')),
              SidePanel(width: botColumnWidth, child: Text('机器人')),
              SizedBox(width: 10),
            ],
          ),
        ),
      ),
    );
    final panels = find.byType(SidePanel);
    expect(tester.getSize(panels.at(0)), const Size(sidebarWidth, 300));
    expect(tester.getSize(panels.at(1)), const Size(botColumnWidth, 300));
    final material = tester.widget<Material>(find.descendant(of: panels.first, matching: find.byType(Material)).first);
    expect(material.color, Theme.of(tester.element(panels.first)).colorScheme.surfaceContainerLowest);
    expect(find.text('内容'), findsOneWidget);
    expect(find.text('机器人'), findsOneWidget);
  });

  testWidgets('SidebarNavRow：选中换实底图标与字重，点按回调', (tester) async {
    var taps = 0;
    await tester.pumpWidget(
      _host(
        SizedBox(
          width: 200,
          child: Column(
            children: [
              SidebarNavRow(
                icon: Icons.api_outlined,
                selectedIcon: Icons.api,
                label: '模型与 API',
                selected: true,
                onTap: () => taps++,
              ),
              const SidebarNavRow(
                icon: Icons.info_outlined,
                selectedIcon: Icons.info,
                label: '关于',
                selected: false,
                onTap: _noop,
              ),
            ],
          ),
        ),
      ),
    );
    expect(find.byIcon(Icons.api), findsOneWidget);
    expect(find.byIcon(Icons.info_outlined), findsOneWidget);
    expect(find.text('模型与 API'), findsOneWidget);
    await tester.tap(find.text('模型与 API'));
    expect(taps, 1);
  });

  testWidgets('SidebarIconButton：28×28、tooltip、高亮换底色', (tester) async {
    var taps = 0;
    await tester.pumpWidget(
      _host(
        Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            SidebarIconButton(icon: Icons.add_rounded, tooltip: '新建对话', onPressed: () => taps++),
            const SidebarIconButton(icon: Icons.settings_outlined, tooltip: '高亮', onPressed: _noop, highlighted: true),
          ],
        ),
      ),
    );
    final buttons = tester.widgetList<IconButton>(find.byType(IconButton)).toList();
    expect(tester.getSize(_face(find.byType(IconButton).first)), const Size(28, 28));
    final scheme = Theme.of(tester.element(find.byType(Scaffold))).colorScheme;
    expect(buttons[0].style!.backgroundColor!.resolve({}), scheme.surface.withValues(alpha: 0));
    expect(buttons[1].style!.backgroundColor!.resolve({}), scheme.surfaceContainerHigh);
    expect(buttons[1].style!.foregroundColor!.resolve({}), scheme.onSurface);
    await tester.tap(find.byTooltip('新建对话'));
    expect(taps, 1);
  });

  testWidgets('compactMenuButtonStyle：菜单钮 28×28，弹出菜单不受按钮尺寸约束、菜单项可点中', (tester) async {
    String? selected;
    await tester.pumpWidget(
      _host(
        PopupMenuButton<String>(
          tooltip: '操作',
          iconSize: 18,
          padding: EdgeInsets.zero,
          style: compactMenuButtonStyle,
          onSelected: (value) => selected = value,
          itemBuilder: (context) => const [
            PopupMenuItem(value: 'rename', child: Text('重命名')),
            PopupMenuItem(value: 'remove', child: Text('移除')),
          ],
        ),
      ),
    );
    expect(tester.getSize(_face(find.byType(IconButton))), const Size(28, 28));
    await tester.tap(find.byTooltip('操作'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('重命名'));
    await tester.pumpAndSettle();
    expect(selected, 'rename');
  });
}

void _noop() {}
