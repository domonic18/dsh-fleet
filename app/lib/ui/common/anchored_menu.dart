import 'package:material_ui/material_ui.dart';

// 锚点控件在 Overlay 坐标系里的矩形；没有 Overlay（裸测试树）时返回 null
Rect? anchorRect(BuildContext context) {
  final box = context.findRenderObject() as RenderBox?;
  final overlay = Overlay.maybeOf(context)?.context.findRenderObject() as RenderBox?;
  if (box == null || overlay == null) return null;
  return box.localToGlobal(Offset.zero, ancestor: overlay) & box.size;
}

/// 在锚点下方弹出菜单；下方空间不足且上方更宽裕时向上翻。宽度 = max(锚点宽, minWidth)，不出屏幕
Future<T?> showAnchoredMenu<T>(
  BuildContext context, {
  required Rect anchor,
  required Widget child,
  double minWidth = 240,
  String dismissLabel = '关闭菜单',
}) {
  final scrim = Theme.of(context).colorScheme.scrim;
  return showGeneralDialog<T>(
    context: context,
    barrierDismissible: true,
    barrierLabel: dismissLabel,
    barrierColor: scrim.withValues(alpha: 0.24),
    transitionDuration: const Duration(milliseconds: 120),
    pageBuilder: (context, _, _) {
      final theme = Theme.of(context);
      final media = MediaQuery.sizeOf(context);
      final width = (anchor.width < minWidth ? minWidth : anchor.width)
          .clamp(8.0, (media.width - 16).clamp(8.0, double.infinity))
          .toDouble();
      final left = anchor.left.clamp(8.0, (media.width - width - 8).clamp(8.0, double.infinity)).toDouble();
      final below = media.height - anchor.bottom - 16;
      final above = anchor.top - 16;
      final openUp = below < 220 && above > below;
      final maxHeight = (openUp ? above : below).clamp(160.0, 420.0).toDouble();
      return Stack(
        children: [
          Positioned(
            left: left,
            width: width,
            top: openUp ? null : anchor.bottom + 4,
            bottom: openUp ? media.height - anchor.top + 4 : null,
            child: Material(
              color: theme.colorScheme.surfaceContainerHigh,
              elevation: 8,
              borderRadius: BorderRadius.circular(12),
              clipBehavior: Clip.antiAlias,
              child: ConstrainedBox(
                constraints: BoxConstraints(maxHeight: maxHeight),
                child: child,
              ),
            ),
          ),
        ],
      );
    },
    transitionBuilder: (context, animation, _, child) => FadeTransition(opacity: animation, child: child),
  );
}
