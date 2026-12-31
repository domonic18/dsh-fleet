import 'package:flutter/gestures.dart';
import 'package:flutter/rendering.dart';
import 'package:material_ui/material_ui.dart';

import '../../client/browser_context_menu.dart';

/// 接上浏览器层：此后右键落在带菜单的区域里时，浏览器自己的右键菜单被压掉
/// （web 默认不屏蔽，macOS 上一按下右键原生菜单就弹出并吞掉松开事件，自己的菜单就永远等不到）
void installContextMenuSupport() => installBrowserContextMenuGuard(handled: contextMenuHandledAt);

/// 右键归属判定：全局坐标下最内层的区域说了算——带菜单的 true；留空的（右键留给浏览器原生菜单，如嵌在里面的输入框）false；
/// 不落在任何区域里也 false
@visibleForTesting
bool contextMenuHandledAt(Offset globalPosition, int viewId) {
  final result = HitTestResult();
  GestureBinding.instance.hitTestInView(result, globalPosition, viewId);
  for (final HitTestEntry entry in result.path) {
    final target = entry.target;
    if (target is _RenderContextMenuRegion) return target.custom;
  }
  return false;
}

/// 带右键菜单的区域：右键松开时回调全局坐标。
/// [onContextMenu] 留空 = 挡住外层区域的右键菜单，自己也不弹，右键留给浏览器原生菜单（嵌在里面的输入框用）
class ContextMenuRegion extends StatelessWidget {
  const ContextMenuRegion({required this.child, this.onContextMenu, this.behavior = HitTestBehavior.deferToChild, super.key});

  final Widget child;
  final ValueChanged<Offset>? onContextMenu;
  final HitTestBehavior behavior;

  @override
  Widget build(BuildContext context) => _ContextMenuRegionMark(
        custom: onContextMenu != null,
        behavior: behavior,
        child: GestureDetector(
          behavior: behavior,
          onSecondaryTapUp: onContextMenu == null ? (_) {} : (details) => onContextMenu!(details.globalPosition),
          child: child,
        ),
      );
}

class _ContextMenuRegionMark extends SingleChildRenderObjectWidget {
  const _ContextMenuRegionMark({required this.custom, required this.behavior, required super.child});

  final bool custom;
  final HitTestBehavior behavior;

  @override
  _RenderContextMenuRegion createRenderObject(BuildContext context) => _RenderContextMenuRegion(custom, behavior);

  @override
  void updateRenderObject(BuildContext context, _RenderContextMenuRegion renderObject) {
    renderObject
      ..custom = custom
      ..behavior = behavior;
  }
}

/// 只为在命中测试路径里留个记号：contextmenu 到来时按坐标问「这次右键归不归自定义菜单」
class _RenderContextMenuRegion extends RenderProxyBoxWithHitTestBehavior {
  _RenderContextMenuRegion(this.custom, HitTestBehavior behavior) : super(behavior: behavior);

  bool custom;
}
