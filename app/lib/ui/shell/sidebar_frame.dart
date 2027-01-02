import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../state/prefs.dart';
import '../common/panel_toggle.dart';

/// 设置页侧栏 / 工作台会话列宽
const double sidebarWidth = 264;

/// 工作台机器人列宽（与右侧会话列之间隔 shellDividerWidth）
const double botColumnWidth = 200;

/// 工作台侧栏总宽：机器人列 +（会话列未收起时）分隔线 + 会话列；标题栏左段与 shellColumnsLayout 都按它算
double agentsSidebarWidth(bool conversationCollapsed) =>
    botColumnWidth + (conversationCollapsed ? 0.0 : shellDividerWidth + sidebarWidth);

// 外壳里所有竖向分隔线（图标栏｜侧栏、侧栏｜内容、内容｜详情面板）同宽，标题栏左段与页面区宽度都按它算
const double shellDividerWidth = 1;

/// 侧栏面板外框：固定宽 + 底色（图标栏与标题栏由 workbench 统一负责）
class SidePanel extends StatelessWidget {
  const SidePanel({required this.child, this.width = sidebarWidth, super.key});

  final Widget child;
  final double width;

  @override
  Widget build(BuildContext context) {
    // Material 而非 Container(color:)：侧栏内的 ListTile 选中色/水波要画在这层上
    return SizedBox(
      width: width,
      child: Material(color: Theme.of(context).colorScheme.surfaceContainerLowest, child: child),
    );
  }
}

/// 侧栏导航行：未选中灰字透明底，选中实底 + 主色描边；设置页的分区菜单复用
class SidebarNavRow extends StatelessWidget {
  const SidebarNavRow({
    required this.icon,
    required this.selectedIcon,
    required this.label,
    required this.selected,
    required this.onTap,
    super.key,
  });

  final IconData icon;
  final IconData selectedIcon;
  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final foreground = selected ? scheme.onSurface : scheme.onSurfaceVariant;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 2),
      child: Material(
        color: selected ? scheme.surfaceContainerHigh : scheme.surface.withValues(alpha: 0),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(8),
          side: selected ? BorderSide(color: scheme.primary.withValues(alpha: 0.22), width: 0.5) : BorderSide.none,
        ),
        child: InkWell(
          borderRadius: BorderRadius.circular(8),
          onTap: onTap,
          child: SizedBox(
            height: 36,
            child: Row(
              children: [
                const SizedBox(width: 10),
                Icon(selected ? selectedIcon : icon, size: 18, color: foreground),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    label,
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
                      color: foreground,
                    ),
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// 主侧栏开合（持久化偏好）：常驻标题栏最左，收起后图标栏与标题栏仍在
class SidebarToggleButton extends ConsumerWidget {
  const SidebarToggleButton({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final collapsed = ref.watch(prefsProvider.select((prefs) => prefs.sidebarCollapsed));
    return PanelToggleButton(
      side: PanelSide.left,
      tooltip: collapsed ? '展开侧栏' : '收起侧栏',
      onPressed: () => ref.read(prefsProvider.notifier).toggleSidebarCollapsed(),
    );
  }
}

/// 0.5px 细线分隔（dsh-Go 风格），左右留白由调用方控制
class SidebarHairline extends StatelessWidget {
  const SidebarHairline({super.key});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      child: Container(height: 0.5, color: Theme.of(context).colorScheme.outlineVariant.withValues(alpha: 0.45)),
    );
  }
}

/// PopupMenuButton 的 constraints 参数约束的是弹出菜单而非按钮，按钮要 28×28 只能走 style
final compactMenuButtonStyle = IconButton.styleFrom(
  minimumSize: const Size(28, 28),
  maximumSize: const Size(28, 28),
  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(7)),
  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
);

/// 侧栏 / 图标栏里 28×28 的轻量图标按钮
class SidebarIconButton extends StatelessWidget {
  const SidebarIconButton({
    required this.icon,
    required this.tooltip,
    required this.onPressed,
    this.highlighted = false,
    this.iconSize = 17,
    super.key,
  });

  final IconData icon;
  final String tooltip;
  final VoidCallback onPressed;
  final bool highlighted;
  final double iconSize;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return IconButton(
      tooltip: tooltip,
      onPressed: onPressed,
      iconSize: iconSize,
      padding: EdgeInsets.zero,
      constraints: const BoxConstraints.tightFor(width: 28, height: 28),
      style: IconButton.styleFrom(
        backgroundColor: highlighted ? scheme.surfaceContainerHigh : scheme.surface.withValues(alpha: 0),
        foregroundColor: highlighted ? scheme.onSurface : scheme.onSurfaceVariant,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(7)),
        // 紧凑按钮的布局尺寸就是 28：移动平台默认 padded 会把热区撑到 48，溢出 40 宽的图标栏并压住相邻控件
        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
      ),
      icon: Icon(icon),
    );
  }
}
