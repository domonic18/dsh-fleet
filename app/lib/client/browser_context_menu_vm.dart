// VM 没有 contextmenu 事件：右键手势链路只靠 GestureDetector
import 'dart:ui' show Offset;

void installBrowserContextMenuGuard({required bool Function(Offset positionInView, int viewId) handled}) {}
