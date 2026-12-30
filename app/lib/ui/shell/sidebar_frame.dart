import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../state/prefs.dart';
import '../../state/shell_nav.dart';
import '../common/panel_toggle.dart';
import '../common/widgets.dart';

const double sidebarWidth = 264;

/// 侧栏公共外框：固定宽 + 底色 + 页头（可选）+ 页面自有内容 + 底部状态行/设置入口（设置唯一入口，仿 Codex）
class SidebarScaffold extends ConsumerWidget {
  const SidebarScaffold({required this.child, this.header, super.key});

  final Widget child;
  final Widget? header;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final page = ref.watch(shellPageProvider);
    final scheme = Theme.of(context).colorScheme;
    // Material 而非 Container(color:)：侧栏内的 ListTile 选中色/水波要画在这层上
    return SizedBox(
      width: sidebarWidth,
      child: Material(
        color: scheme.surfaceContainerLowest,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            ?header,
            Expanded(child: child),
            const SidebarHairline(),
            _Footer(
              selected: page == shellPageSettings,
              onSettings: () => ref.read(shellPageProvider.notifier).select(shellPageSettings),
            ),
          ],
        ),
      ),
    );
  }
}

/// 对话页侧栏骨架：页头「消息」+ 创建机器人 + 页面自有内容 + 底部状态行（仿飞书消息列表）
class WorkbenchSidebar extends StatelessWidget {
  const WorkbenchSidebar({required this.onAddBot, required this.child, super.key});

  final VoidCallback onAddBot;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return SidebarScaffold(
      header: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const SizedBox(height: 8),
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 4, 8, 4),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    '消息',
                    style: theme.textTheme.titleMedium?.copyWith(fontSize: 17, fontWeight: FontWeight.w700),
                  ),
                ),
                SidebarIconButton(icon: Icons.add_rounded, tooltip: '创建机器人', onPressed: onAddBot),
              ],
            ),
          ),
          const SidebarHairline(),
        ],
      ),
      child: child,
    );
  }
}

/// 侧栏导航行：未选中灰字透明底，选中实底 + 主色描边；设置页的分区菜单也复用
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
                    style: TextStyle(fontSize: 13, fontWeight: selected ? FontWeight.w600 : FontWeight.w500, color: foreground),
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

class _Footer extends StatelessWidget {
  const _Footer({required this.selected, required this.onSettings});

  final bool selected;
  final VoidCallback onSettings;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Padding(
      padding: const EdgeInsets.fromLTRB(14, 8, 8, 8),
      child: Row(
        children: [
          const StatusDot('ready'),
          const SizedBox(width: 8),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text('本机工作台', style: theme.textTheme.bodySmall?.copyWith(fontSize: 12.5, fontWeight: FontWeight.w600, color: scheme.onSurface), overflow: TextOverflow.ellipsis),
                Text('监听 127.0.0.1', style: theme.textTheme.labelSmall?.copyWith(color: scheme.onSurfaceVariant), overflow: TextOverflow.ellipsis),
              ],
            ),
          ),
          const SidebarToggleButton(),
          SidebarIconButton(
            icon: Icons.settings_outlined,
            tooltip: '设置',
            highlighted: selected,
            onPressed: onSettings,
          ),
        ],
      ),
    );
  }
}

/// 主侧栏开合（持久化偏好）：收起后同一按钮出现在内容区左上角（会话头部 / CollapsedSidebarHost）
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

/// 没有会话头部的页面（空态 / 设置分区）：侧栏收起时在内容区左上角放展开按钮
class CollapsedSidebarHost extends ConsumerWidget {
  const CollapsedSidebarHost({required this.child, super.key});

  final Widget child;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final collapsed = ref.watch(prefsProvider.select((prefs) => prefs.sidebarCollapsed));
    if (!collapsed) return child;
    // expand：子内容撑满可用区域，否则 Stack 按子内容尺寸收窄会把左上角的按钮裁掉
    return Stack(
      fit: StackFit.expand,
      children: [child, const Positioned(top: 10, left: 8, child: SidebarToggleButton())],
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

/// 侧栏里 28×28 的轻量图标按钮
class SidebarIconButton extends StatelessWidget {
  const SidebarIconButton({required this.icon, required this.tooltip, required this.onPressed, this.highlighted = false, this.iconSize = 17, super.key});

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
      ),
      icon: Icon(icon),
    );
  }
}
