import 'package:material_ui/material_ui.dart';

import '../../client/dto.dart';
import '../common/anchored_menu.dart';
import '../common/widgets.dart';
import 'capsules.dart';
import 'effort_picker.dart';

/// 对话头部：浮动标题胶囊（标题 + 状态点 + Agent）｜模型/思考深度胶囊 + 详情面板 + 操作菜单
class ConversationHeader extends StatelessWidget {
  const ConversationHeader({
    required this.conversation,
    required this.agent,
    required this.panelOpen,
    required this.onRename,
    required this.onDetail,
    required this.onDelete,
    required this.onTogglePanel,
    this.onModel,
    this.onEffort,
    super.key,
  });

  final ConversationRecord conversation;
  final CatalogItem? agent;
  final bool panelOpen;
  final VoidCallback onRename;
  final VoidCallback onDetail;
  final VoidCallback onDelete;
  final VoidCallback onTogglePanel;
  // 为空（ACP / 无 Agent）时隐藏模型胶囊；回调带胶囊锚点，菜单在其下方展开
  final void Function(Rect anchor)? onModel;
  // 为空（ACP / 无思考深度可选）时隐藏思考深度胶囊
  final void Function(Rect anchor)? onEffort;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final muted = theme.textTheme.labelSmall?.copyWith(color: scheme.onSurfaceVariant);
    final agent = this.agent;
    final onModel = this.onModel;
    final onEffort = this.onEffort;
    final model = agent == null || onModel == null ? null : effectiveModel(conversation, agent);
    final effort = agent == null || onEffort == null || agent.efforts.isEmpty ? null : effectiveEffortLabel(conversation, agent);
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 960),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 10, 8, 6),
          child: Row(
            children: [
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
                          conversation.title.isEmpty ? '新对话' : conversation.title,
                          style: theme.textTheme.bodyMedium?.copyWith(fontSize: 14, fontWeight: FontWeight.w600),
                          overflow: TextOverflow.ellipsis,
                        ),
                        const SizedBox(height: 2),
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            StatusDot(conversation.status),
                            const SizedBox(width: 6),
                            Flexible(
                              child: Text(
                                '${agent?.label ?? conversation.agentId} · ${conversation.kind}',
                                style: muted,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              if (model != null && onModel != null) _HeaderPill(label: model, onTap: onModel),
              if (effort != null && onEffort != null) ...[
                if (model != null) const SizedBox(width: 6),
                _HeaderPill(icon: Icons.psychology_outlined, label: effort, onTap: onEffort),
              ],
              IconButton(
                tooltip: '对话详情面板',
                onPressed: onTogglePanel,
                iconSize: 20,
                icon: Icon(
                  panelOpen ? Icons.view_sidebar : Icons.view_sidebar_outlined,
                  color: panelOpen ? scheme.primary : null,
                ),
              ),
              PopupMenuButton<String>(
                tooltip: '对话操作',
                onSelected: (action) {
                  if (action == 'rename') onRename();
                  if (action == 'detail') onDetail();
                  if (action == 'delete') onDelete();
                },
                itemBuilder: (context) => const [
                  PopupMenuItem(value: 'rename', child: Text('重命名')),
                  PopupMenuItem(value: 'detail', child: Text('详情')),
                  PopupMenuItem(value: 'delete', child: Text('删除对话')),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _HeaderPill extends StatelessWidget {
  const _HeaderPill({required this.label, required this.onTap, this.icon});

  final String label;
  final void Function(Rect anchor) onTap;
  final IconData? icon;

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
              if (icon != null) ...[
                Icon(icon, size: 14, color: scheme.onSurfaceVariant),
                const SizedBox(width: 5),
              ],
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
