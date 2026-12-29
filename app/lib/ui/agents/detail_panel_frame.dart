import 'package:material_ui/material_ui.dart';

class DetailPanelTab {
  const DetailPanelTab({required this.id, required this.label, required this.icon});

  final String id;
  final String label;
  final IconData icon;
}

/// 右侧详情面板公共外框：标题 + 关闭、Agent 行 + 重命名、tab 胶囊、内容区
class DetailPanelFrame extends StatelessWidget {
  const DetailPanelFrame({
    required this.icon,
    required this.agentLabel,
    required this.renameTooltip,
    required this.onRename,
    required this.onClose,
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
  final VoidCallback onClose;
  final List<DetailPanelTab> tabs;
  final String activeTab;
  final ValueChanged<String> onTab;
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
            padding: const EdgeInsets.fromLTRB(12, 8, 8, 2),
            child: Row(
              children: [
                Expanded(child: Text('对话详情', style: theme.textTheme.titleSmall)),
                IconButton(
                  tooltip: '关闭详情面板',
                  onPressed: onClose,
                  iconSize: 16,
                  padding: EdgeInsets.zero,
                  constraints: const BoxConstraints.tightFor(width: 28, height: 28),
                  style: IconButton.styleFrom(
                    backgroundColor: scheme.surfaceContainerHigh,
                    foregroundColor: scheme.onSurface,
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(7)),
                  ),
                  icon: const Icon(Icons.view_sidebar),
                ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 6, 8, 8),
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
      shape: StadiumBorder(side: selected ? BorderSide(color: scheme.primary.withValues(alpha: 0.22), width: 0.5) : BorderSide.none),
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
