import 'dart:js_interop';

import 'package:web/web.dart' as web;

bool _installed = false;
bool _refocusPending = false;

// 开着无障碍语义树时，引擎按 DOM 焦点决定哪个输入框在编辑。语义控件都是可聚焦元素，点按钮 / tab / 链接时引擎会把 DOM 焦点挪过去，
// 输入框失焦的瞬间它先停掉编辑态，再排一个异步任务把焦点上交视图根；可框架并不让输入框失焦，下一帧引擎又把焦点还给输入框——
// 迟到的那个任务于是把刚回来的焦点再抢走并再停一次编辑态。从此框架认为输入框有焦点、引擎没有编辑态，再怎么点都打不进字
// （Flutter 3.50.4 实证，点 tab → 点文件行 → 关预览一轮约一成概率；不开语义树的普通使用不受影响）。
// 这里只记下「这次鼠标按下把 DOM 焦点交给了一个此前没有焦点的输入框」：框架若仍认为它有焦点，就是踩到了上面这个竞态，
// 输入框在 onTap 里读这个标记（consumeFieldRefocus）后重走一遍失焦 → 聚焦
void installBrowserTextFocusGuard() {
  if (_installed) return;
  _installed = true;
  web.document.addEventListener(
    'mousedown',
    (web.Event event) {
      final mouse = event as web.MouseEvent;
      if (mouse.button != 0) return;
      final target = mouse.target;
      final editable = target != null && target.isA<web.Element>()
          ? (target as web.Element).closest('[data-semantics-role="text-field"]')
          : null;
      _refocusPending = editable != null && !identical(editable, web.document.activeElement);
    }.toJS,
    web.AddEventListenerOptions(capture: true),
  );
}

/// 最近一次鼠标按下是否把 DOM 焦点交给了一个此前没有焦点的输入框；读过即清
bool consumeFieldRefocus() {
  final pending = _refocusPending;
  _refocusPending = false;
  return pending;
}
