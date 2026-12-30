import 'package:material_ui/material_ui.dart';

import '../common/anchored_menu.dart';
import '../common/panel_toggle.dart';
import '../common/widgets.dart';
import '../shell/sidebar_frame.dart';

/// 会话头部公共骨架：侧栏开合｜对话列表｜标题胶囊（标题 + 状态点 + 副标题）｜模型胶囊 + 详情面板 + 操作菜单
class SessionHeaderBar extends StatelessWidget {
  const SessionHeaderBar({
    required this.title,
    required this.status,
    required this.subtitle,
    required this.onRename,
    required this.onDetail,
    required this.deleteLabel,
    required this.onDelete,
    required this.onTogglePanel,
    this.onToggleConversations,
    this.model,
    this.onModel,
    super.key,
  });

  final String title;
  final String status;
  final String subtitle;
  final VoidCallback onRename;
  final VoidCallback onDetail;
  final String deleteLabel;
  final VoidCallback onDelete;
  final VoidCallback onTogglePanel;
  // 对话列表侧面板的开关（回调为空时隐藏入口）
  final VoidCallback? onToggleConversations;
  // 为空或回调为空时隐藏模型胶囊；回调带胶囊锚点，菜单在其下方展开
  final String? model;
  final void Function(Rect anchor)? onModel;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final muted = theme.textTheme.labelSmall?.copyWith(color: scheme.onSurfaceVariant);
    final model = this.model;
    final onModel = this.onModel;
    final showModel = model != null && onModel != null;
    final onToggleConversations = this.onToggleConversations;
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 960),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(8, 10, 8, 6),
          child: Row(
            children: [
              const SidebarToggleButton(),
              if (onToggleConversations != null)
                PanelToggleButton(side: PanelSide.left, tooltip: '对话列表', onPressed: onToggleConversations),
              const SizedBox(width: 8),
              Expanded(
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: Container(
                    padding: const EdgeInsets.fromLTRB(12, 7, 12, 7),
                    decoration: BoxDecoration(color: scheme.surfaceContainerLow, borderRadius: BorderRadius.circular(14)),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          title,
                          style: theme.textTheme.bodyMedium?.copyWith(fontSize: 14, fontWeight: FontWeight.w600),
                          overflow: TextOverflow.ellipsis,
                        ),
                        const SizedBox(height: 2),
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            StatusDot(status),
                            const SizedBox(width: 6),
                            Flexible(
                              child: Text(subtitle, style: muted, overflow: TextOverflow.ellipsis),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              if (showModel) HeaderPill(label: model, onTap: onModel),
              PanelToggleButton(side: PanelSide.right, tooltip: '对话详情面板', onPressed: onTogglePanel),
              PopupMenuButton<String>(
                tooltip: '对话操作',
                onSelected: (action) {
                  if (action == 'rename') onRename();
                  if (action == 'detail') onDetail();
                  if (action == 'delete') onDelete();
                },
                itemBuilder: (context) => [
                  const PopupMenuItem(value: 'rename', child: Text('重命名')),
                  const PopupMenuItem(value: 'detail', child: Text('详情')),
                  PopupMenuItem(value: 'delete', child: Text(deleteLabel)),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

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
          padding: const EdgeInsets.fromLTRB(12, 6, 8, 6),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 140),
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
