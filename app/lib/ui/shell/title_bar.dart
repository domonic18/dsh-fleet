import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../state/detail_panel.dart';
import '../../state/prefs.dart';
import '../../state/session_selection.dart';
import '../../state/shell_nav.dart';
import '../agents/detail_panel.dart' show detailPanelLayout;
import '../agents/detail_panel_frame.dart' show DetailPanelHeader;
import '../common/anchored_menu.dart';
import '../common/widgets.dart';
import 'app_rail.dart' show railWidth;
import 'sidebar_frame.dart';
import 'title_bar_strips.dart';

const double titleBarHeight = 36;

// 左段的宽 = 图标栏 + 分隔线 + 侧栏，侧栏收起时只剩图标栏（与下方「图标栏 | 侧栏」那行同口径）
double _leftHeaderWidth(bool sidebarCollapsed) => railWidth + (sidebarCollapsed ? 0.0 : shellDividerWidth + sidebarWidth);

/// 标题栏（orca 式三段）：左列 header（开合钮 + 应用名）｜ 内容标题栏（会话标题胶囊 + 动作）｜ 右侧面板头部（面板停靠时）
class TitleBar extends ConsumerWidget {
  const TitleBar({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final scheme = Theme.of(context).colorScheme;
    final page = ref.watch(shellPageProvider);
    final collapsed = ref.watch(prefsProvider.select((prefs) => prefs.sidebarCollapsed));
    final panelOpen = ref.watch(detailPanelProvider.select((panel) => panel.open));
    final selection = ref.watch(effectiveSelectionProvider);
    return LayoutBuilder(
      builder: (context, constraints) {
        // 页面区宽度 = 标题栏宽度 - 图标栏 - 分隔线，与 agents_page 的 LayoutBuilder 同口径
        final panel = detailPanelLayout(
          constraints.maxWidth - railWidth - shellDividerWidth,
          open: panelOpen,
          conversationId: selection.conversationId,
          sessionId: selection.sessionId,
        );
        return SizedBox(
          height: titleBarHeight,
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              SizedBox(width: _leftHeaderWidth(collapsed), child: _LeftHeader(collapsed: collapsed)),
              const VerticalDivider(width: shellDividerWidth),
              Expanded(
                child: _Segment(
                  padding: const EdgeInsets.only(left: 8, right: 6),
                  child: page == shellPageSettings ? const SettingsTitleStrip() : SessionTitleStrip(panelFits: panel.fits),
                ),
              ),
              if (page == shellPageAgents && panel.docked) ...[
                const VerticalDivider(width: shellDividerWidth),
                SizedBox(width: panel.width, child: _Segment(color: scheme.surfaceContainerLowest, child: const DetailPanelHeader())),
              ],
            ],
          ),
        );
      },
    );
  }
}

/// 左列 header：开合钮 + 应用名，与图标栏、侧栏同色，整列读起来是一块面板
class _LeftHeader extends StatelessWidget {
  const _LeftHeader({required this.collapsed});

  final bool collapsed;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return _Segment(
      color: theme.colorScheme.surfaceContainerLowest,
      bottomLine: false,
      padding: const EdgeInsets.only(left: 6),
      child: Row(
        children: [
          const SidebarToggleButton(),
          if (!collapsed) ...[
            const SizedBox(width: 8),
            Text('dsh-fleet', style: theme.textTheme.bodySmall?.copyWith(fontSize: 12, color: theme.colorScheme.onSurfaceVariant, fontWeight: FontWeight.w600)),
          ],
        ],
      ),
    );
  }
}

/// 标题栏的一段：底色 + 留白 + 底部 1px 线。线的位置恒占位（不画线的段填自己的底色），各段内容才垂直对齐
class _Segment extends StatelessWidget {
  const _Segment({required this.child, this.color, this.padding = EdgeInsets.zero, this.bottomLine = true});

  final Widget child;
  final Color? color;
  final EdgeInsetsGeometry padding;
  final bool bottomLine;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final surface = color ?? scheme.surface;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Expanded(child: Material(color: surface, child: Padding(padding: padding, child: child))),
        ColoredBox(color: bottomLine ? scheme.outlineVariant : surface, child: const SizedBox(height: 1)),
      ],
    );
  }
}

/// 标题胶囊：状态点 + 标题（flex 截断）；status 为空不画点
class SessionTitleTab extends StatelessWidget {
  const SessionTitleTab({required this.title, this.status, super.key});

  final String title;
  final String? status;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final status = this.status;
    return Container(
      key: const Key('session-title'),
      height: 26,
      padding: const EdgeInsets.symmetric(horizontal: 10),
      decoration: BoxDecoration(color: scheme.surfaceContainer, borderRadius: BorderRadius.circular(10)),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (status != null) ...[StatusDot(status), const SizedBox(width: 6)],
          Flexible(
            child: Text(
              title,
              style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: scheme.onSurface),
              overflow: TextOverflow.ellipsis,
            ),
          ),
        ],
      ),
    );
  }
}

/// 可点胶囊（模型等）：点击在胶囊下方弹出锚定菜单，回调带胶囊锚点矩形
class HeaderPill extends StatelessWidget {
  const HeaderPill({required this.label, required this.onTap, super.key});

  final String label;
  final void Function(Rect anchor) onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Material(
      color: scheme.surfaceContainerHigh,
      shape: const StadiumBorder(),
      child: InkWell(
        customBorder: const StadiumBorder(),
        onTap: () {
          final anchor = anchorRect(context);
          if (anchor != null) onTap(anchor);
        },
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 5, 8, 5),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 160),
                child: Text(label, style: TextStyle(fontSize: 12.5, color: scheme.onSurface), overflow: TextOverflow.ellipsis),
              ),
              const SizedBox(width: 2),
              Icon(Icons.expand_more_rounded, size: 16, color: scheme.onSurfaceVariant),
            ],
          ),
        ),
      ),
    );
  }
}
