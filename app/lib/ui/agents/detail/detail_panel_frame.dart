import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../state/detail_panel.dart';
import '../../common/panel_toggle.dart';

const detailPanelTitle = '对话详情';

/// 面板头部，画在标题栏行右段（orca 式）：面板开着时关闭钮就在窗口右上角，面板自身不再有标题行
class DetailPanelHeader extends ConsumerWidget {
  const DetailPanelHeader({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return Padding(
      padding: const EdgeInsets.only(left: 12, right: 6),
      child: Row(
        children: [
          Text(detailPanelTitle, style: Theme.of(context).textTheme.titleSmall),
          const Spacer(),
          PanelToggleButton(
            side: PanelSide.right,
            tooltip: '关闭详情面板',
            onPressed: () => ref.read(detailPanelProvider.notifier).close(),
          ),
        ],
      ),
    );
  }
}

class DetailPanelTab {
  const DetailPanelTab(this.id, {required this.label, required this.icon});

  final DetailTab id;
  final String label;
  final IconData icon;
}

/// 右侧详情面板公共外框：Agent 行 + 重命名、tab 胶囊、内容区（标题与关闭钮在标题栏，见 DetailPanelHeader）
class DetailPanelFrame extends StatelessWidget {
  const DetailPanelFrame({
    required this.icon,
    required this.agentLabel,
    required this.renameTooltip,
    required this.onRename,
    required this.tabs,
    required this.activeTab,
    required this.onTab,
    required this.child,
    super.key,
  });

  final Widget icon;
  final String agentLabel;
  final String renameTooltip;
  final VoidCallback onRename;
  final List<DetailPanelTab> tabs;
  final DetailTab activeTab;
  final ValueChanged<DetailTab> onTab;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Material(
      color: scheme.surface,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 8, 8, 8),
            child: Row(
              children: [
                icon,
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    agentLabel,
                    style: theme.textTheme.titleSmall?.copyWith(fontSize: 14),
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                IconButton(
                  tooltip: renameTooltip,
                  onPressed: onRename,
                  iconSize: 18,
                  visualDensity: VisualDensity.compact,
                  icon: Icon(Icons.edit_outlined, color: scheme.onSurfaceVariant),
                ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 0, 12, 10),
            child: Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                for (final tab in tabs) _PanelChip(tab: tab, selected: activeTab == tab.id, onTap: () => onTab(tab.id)),
              ],
            ),
          ),
          const Divider(height: 1),
          Expanded(child: child),
        ],
      ),
    );
  }
}

class _PanelChip extends StatelessWidget {
  const _PanelChip({required this.tab, required this.selected, required this.onTap});

  final DetailPanelTab tab;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final foreground = selected ? scheme.onSurface : scheme.onSurfaceVariant;
    return Material(
      color: selected ? scheme.surfaceContainerHigh : scheme.surface.withValues(alpha: 0),
      shape: StadiumBorder(
        side: selected ? BorderSide(color: scheme.primary.withValues(alpha: 0.22), width: 0.5) : BorderSide.none,
      ),
      child: InkWell(
        customBorder: const StadiumBorder(),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(tab.icon, size: 14, color: foreground),
              const SizedBox(width: 4),
              Text(tab.label, style: TextStyle(fontSize: 11.5, color: foreground)),
            ],
          ),
        ),
      ),
    );
  }
}
