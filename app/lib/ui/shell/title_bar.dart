import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../state/prefs.dart';
import '../../state/shell_nav.dart';
import '../agents/detail_panel.dart' show detailPanelMinWidth;
import '../common/anchored_menu.dart';
import '../common/widgets.dart';
import 'app_rail.dart';
import 'sidebar_frame.dart';
import 'title_bar_strips.dart';

const double titleBarHeight = 36;

/// 跨图标栏与侧栏的通栏标题栏：左 = 侧栏开合 + 应用名，中 = 会话标题胶囊 + 新建对话，右 = 模型 / 详情面板 / 操作菜单
class TitleBar extends ConsumerWidget {
  const TitleBar({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final page = ref.watch(shellPageProvider);
    final collapsed = ref.watch(prefsProvider.select((prefs) => prefs.sidebarCollapsed));
    return LayoutBuilder(
      builder: (context, constraints) {
        // 页面区宽度 = 标题栏宽度 - 图标栏 - 分隔线，与 agents_page 的 LayoutBuilder 同口径
        final panelFits = constraints.maxWidth - railWidth - 1 >= detailPanelMinWidth;
        return SizedBox(
          height: titleBarHeight,
          child: Material(
            color: scheme.surfaceContainerLowest,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 6),
              child: Row(
                children: [
                  const SidebarToggleButton(),
                  const SizedBox(width: 10),
                  if (!collapsed) ...[
                    Text('dsh-fleet', style: theme.textTheme.labelSmall?.copyWith(color: scheme.onSurfaceVariant, fontWeight: FontWeight.w600)),
                    const SizedBox(width: 10),
                  ],
                  Expanded(
                    child: page == shellPageSettings ? const SettingsTitleStrip() : SessionTitleStrip(panelFits: panelFits),
                  ),
                ],
              ),
            ),
          ),
        );
      },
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
      decoration: BoxDecoration(color: scheme.surfaceContainerLow, borderRadius: BorderRadius.circular(10)),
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
