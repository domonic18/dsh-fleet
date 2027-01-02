import 'package:material_ui/material_ui.dart';

enum PanelSide { left, right }

/// 面板开关图形（仿 orca SidebarToggleIcon）：圆角外框 + 实心侧栏列，左右两种；开合同一图形
class PanelIcon extends StatelessWidget {
  const PanelIcon({required this.side, this.size = 16, super.key});

  final PanelSide side;
  final double size;

  @override
  Widget build(BuildContext context) {
    return SizedBox.square(
      dimension: size,
      child: CustomPaint(
        painter: PanelIconPainter(
          side: side,
          color: IconTheme.of(context).color ?? Theme.of(context).colorScheme.onSurfaceVariant,
        ),
      ),
    );
  }
}

class PanelIconPainter extends CustomPainter {
  const PanelIconPainter({required this.side, required this.color});

  final PanelSide side;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.scale(size.width / 16, size.height / 16);
    final paint = Paint()..color = color;
    final column = side == PanelSide.left
        ? RRect.fromRectAndCorners(
            const Rect.fromLTWH(1.5, 3.5, 4.5, 9),
            topLeft: const Radius.circular(2.2),
            bottomLeft: const Radius.circular(2.2),
          )
        : RRect.fromRectAndCorners(
            const Rect.fromLTWH(10, 3.5, 4.5, 9),
            topRight: const Radius.circular(2.2),
            bottomRight: const Radius.circular(2.2),
          );
    canvas.drawRRect(column, paint);
    paint
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.4;
    canvas.drawRRect(RRect.fromRectAndRadius(const Rect.fromLTWH(1.5, 3.5, 13, 9), const Radius.circular(2.2)), paint);
  }

  @override
  bool shouldRepaint(PanelIconPainter oldDelegate) => oldDelegate.side != side || oldDelegate.color != color;
}

/// 面板开合按钮：无边框无底色的 28×28 轻按钮，hover 提亮到 onSurface
class PanelToggleButton extends StatelessWidget {
  const PanelToggleButton({required this.side, required this.tooltip, required this.onPressed, super.key});

  final PanelSide side;
  final String tooltip;
  // null = 置灰
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return IconButton(
      tooltip: tooltip,
      onPressed: onPressed,
      iconSize: 16,
      padding: EdgeInsets.zero,
      constraints: const BoxConstraints.tightFor(width: 28, height: 28),
      // styleFrom 只收纯色（会把 WidgetStateColor 包成忽略状态的属性），hover 提亮须直接给 ButtonStyle
      style: ButtonStyle(
        foregroundColor: WidgetStateProperty.resolveWith(
          (states) => states.contains(WidgetState.hovered) ? scheme.onSurface : scheme.onSurfaceVariant,
        ),
        shape: WidgetStatePropertyAll(RoundedRectangleBorder(borderRadius: BorderRadius.circular(7))),
        // 布局尺寸就是 28：移动平台默认 padded 会把热区撑到 48，放不进 40 宽的图标栏
        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
      ),
      icon: PanelIcon(side: side),
    );
  }
}
