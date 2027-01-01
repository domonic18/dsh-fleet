import 'dart:js_interop';
import 'dart:ui' show Offset;

import 'package:web/web.dart' as web;

bool _installed = false;

/// 拦在 capture 阶段、拿坐标直接问 Flutter：落在自带右键菜单的区域里才压掉浏览器原生菜单，其余位置（输入框、可选文本）不动。
/// 不能依赖 Flutter 的按下事件先到——开着无障碍语义树时引擎会把按下事件延后约 200ms，排在 contextmenu 之后
void installBrowserContextMenuGuard({required bool Function(Offset positionInView, int viewId) handled}) {
  if (_installed) return;
  _installed = true;
  web.document.addEventListener(
    'contextmenu',
    (web.Event event) {
      final mouse = event as web.MouseEvent;
      final x = mouse.clientX.toDouble();
      final y = mouse.clientY.toDouble();
      final view = _viewAt(x, y);
      if (view != null && handled(Offset(x - view.left, y - view.top), view.viewId)) event.preventDefault();
    }.toJS,
    web.AddEventListenerOptions(capture: true),
  );
}

// flutter-view 的 CSS 像素即 Flutter 逻辑像素（全页应用，宿主不做 CSS 缩放），所以 client 坐标减去视图左上角就是全局逻辑坐标
({double left, double top, int viewId})? _viewAt(double x, double y) {
  final views = web.document.querySelectorAll('flutter-view');
  for (int index = 0; index < views.length; index += 1) {
    final web.Element? element = views.item(index) as web.Element?;
    if (element == null) continue;
    final rect = element.getBoundingClientRect();
    if (x < rect.left || x > rect.right || y < rect.top || y > rect.bottom) continue;
    return (left: rect.left, top: rect.top, viewId: int.tryParse(element.getAttribute('flt-view-id') ?? '') ?? 0);
  }
  return null;
}
