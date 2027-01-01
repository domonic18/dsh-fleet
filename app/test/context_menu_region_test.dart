import 'package:fleet/ui/common/context_menu_region.dart';
import 'package:flutter/gestures.dart' show kPrimaryButton, kSecondaryButton;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

const _inner = Key('inner');
// 宿主把 200×40 的区域摆在屏幕正中（800×600）：(20, 20) 在区域之外，(320, 300) 在区域内、居中的内层之外
const _outside = Offset(20, 20);
const _outerOnly = Offset(320, 300);
const _testView = 0;

Widget _host(Widget child) => MaterialApp(
  home: Scaffold(
    body: Center(child: SizedBox(width: 200, height: 40, child: child)),
  ),
);

Widget _customRegion(
  Key? key,
  void Function(Offset position) onContextMenu,
  Widget child, {
  HitTestBehavior behavior = HitTestBehavior.deferToChild,
}) => ContextMenuRegion(key: key, behavior: behavior, onContextMenu: onContextMenu, child: child);

// 屏蔽原生菜单的判定 = 浏览器 contextmenu 到来时按坐标做的命中测试
bool _handledAt(WidgetTester tester, Finder finder) => contextMenuHandledAt(tester.getCenter(finder), _testView);

Future<void> _clickAt(WidgetTester tester, Offset position, int buttons) async {
  await tester.tapAt(position, buttons: buttons);
  await tester.pump();
}

void main() {
  testWidgets('右键松开回调全局坐标，落点判定为自定义菜单；左键不回调；区域之外不归自定义菜单', (tester) async {
    final positions = <Offset>[];
    await tester.pumpWidget(
      _host(
        ContextMenuRegion(
          onContextMenu: positions.add,
          child: const ColoredBox(color: Color(0xFF000000)),
        ),
      ),
    );
    final region = find.byType(ContextMenuRegion);
    final center = tester.getCenter(region);
    expect(_handledAt(tester, region), isTrue);
    expect(contextMenuHandledAt(_outside, _testView), isFalse);
    await _clickAt(tester, center, kPrimaryButton);
    expect(positions, isEmpty);
    await _clickAt(tester, center, kSecondaryButton);
    expect(positions, [center]);
  });

  testWidgets('behavior 决定子控件没盖到的地方是否归自己：响应右键与屏蔽原生菜单同口径', (tester) async {
    for (final (behavior, expected) in [(HitTestBehavior.deferToChild, false), (HitTestBehavior.translucent, true)]) {
      var hits = 0;
      await tester.pumpWidget(
        _host(
          ContextMenuRegion(
            behavior: behavior,
            onContextMenu: (_) => hits++,
            child: const Align(alignment: Alignment.centerLeft, child: SizedBox(width: 20, height: 20)),
          ),
        ),
      );
      await _clickAt(tester, tester.getCenter(find.byType(ContextMenuRegion)), kSecondaryButton);
      expect(hits, expected ? 1 : 0, reason: '$behavior');
      expect(_handledAt(tester, find.byType(ContextMenuRegion)), expected, reason: '$behavior');
    }
  });

  testWidgets('嵌套在带菜单的外层里：内层自己处理右键，外层只在点到自己时响应', (tester) async {
    final handled = <String>[];
    await tester.pumpWidget(
      _host(
        _customRegion(
          null,
          (_) => handled.add('outer'),
          Center(
            child: SizedBox(
              width: 60,
              height: 20,
              child: _customRegion(_inner, (_) => handled.add('inner'), const ColoredBox(color: Color(0xFF000000))),
            ),
          ),
          behavior: HitTestBehavior.translucent,
        ),
      ),
    );
    final inner = find.byKey(_inner);
    await _clickAt(tester, tester.getCenter(inner), kSecondaryButton);
    expect(handled, ['inner']);
    expect(_handledAt(tester, inner), isTrue);
    await _clickAt(tester, _outerOnly, kSecondaryButton);
    expect(handled, ['inner', 'outer']);
    expect(contextMenuHandledAt(_outerOnly, _testView), isTrue);
  });

  testWidgets('留空的内层挡住外层菜单：右键谁都不弹、落点不屏蔽原生菜单（留给浏览器），左键照常', (tester) async {
    var outer = 0;
    var taps = 0;
    await tester.pumpWidget(
      _host(
        _customRegion(
          null,
          (_) => outer++,
          Center(
            child: SizedBox(
              width: 100,
              height: 20,
              child: ContextMenuRegion(
                key: _inner,
                child: InkWell(onTap: () => taps++, child: const Text('输入框')),
              ),
            ),
          ),
          behavior: HitTestBehavior.translucent,
        ),
      ),
    );
    final inner = find.byKey(_inner);
    await _clickAt(tester, tester.getCenter(inner), kSecondaryButton);
    expect(outer, 0);
    expect(_handledAt(tester, inner), isFalse);
    await tester.tap(find.text('输入框'));
    expect(taps, 1);
    await _clickAt(tester, _outerOnly, kSecondaryButton);
    expect(outer, 1);
    expect(contextMenuHandledAt(_outerOnly, _testView), isTrue);
  });
}
