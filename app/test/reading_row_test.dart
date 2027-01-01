import 'package:flutter/foundation.dart' show debugDefaultTargetPlatformOverride, TargetPlatform;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:fleet/ui/common/widgets.dart';

Widget _list() => MaterialApp(
  home: Scaffold(
    body: ListView(
      padding: const EdgeInsets.symmetric(vertical: 8),
      children: const [
        ReadingRow(SizedBox(height: 24, key: Key('a'))),
        ReadingRow(SizedBox(height: 24)),
      ],
    ),
  ),
);

// 桌面平台才自动挂 Scrollbar（与浏览器里 macOS 宿主一致）
void _useMacPlatform() {
  debugDefaultTargetPlatformOverride = TargetPlatform.macOS;
  addTearDown(() => debugDefaultTargetPlatformOverride = null);
}

void main() {
  testWidgets('滚动列表铺满工作区：滚动条贴右缘，行内容居中限宽 720 并靠左', (tester) async {
    _useMacPlatform();
    await tester.pumpWidget(_list());
    await tester.pumpAndSettle();
    final bar = tester.getRect(find.byType(Scrollbar));
    expect(bar.left, 0);
    expect(bar.right, 800);
    final row = tester.getRect(find.byKey(const Key('a')));
    expect(row.left, closeTo(56, 0.5));
    expect(row.width, closeTo(688, 0.5));
  });

  testWidgets('窄视口：行内容铺满并留 16 边距', (tester) async {
    _useMacPlatform();
    tester.view.physicalSize = const Size(600, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(_list());
    await tester.pumpAndSettle();
    final row = tester.getRect(find.byKey(const Key('a')));
    expect(row.left, closeTo(16, 0.5));
    expect(row.width, closeTo(568, 0.5));
  });
}
