import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../common/widgets.dart';
import '../../shell/sidebar_frame.dart';
import 'bot_actions.dart';
import 'bot_avatar.dart';
import 'bot_overview.dart';

/// 侧栏机器人列的一行：头像（运行/待确认角标）+ 名称（置顶 / 未读）+ 预览一行；
/// 选中或悬停时行尾换成机器人操作菜单，否则显示最近消息时间
class BotRow extends ConsumerStatefulWidget {
  const BotRow({required this.summary, required this.selected, required this.onSelect, super.key});

  final BotSummary summary;
  final bool selected;
  final VoidCallback onSelect;

  @override
  ConsumerState<BotRow> createState() => _BotRowState();
}

class _BotRowState extends ConsumerState<BotRow> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final summary = widget.summary;
    final workspace = summary.workspace;
    final muted = theme.textTheme.labelSmall?.copyWith(color: scheme.onSurfaceVariant);
    final showMenu = widget.selected || _hovered;
    return MouseRegion(
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 1),
        child: Material(
          color: widget.selected ? scheme.primary.withValues(alpha: 0.14) : scheme.surface.withValues(alpha: 0),
          borderRadius: BorderRadius.circular(8),
          child: InkWell(
            borderRadius: BorderRadius.circular(8),
            onTap: widget.onSelect,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(8, 7, 4, 7),
              child: Row(
                children: [
                  BotAvatar.forBot(
                    workspace,
                    size: 24,
                    tone: summary.running ? StatusTone.running : (summary.pending ? StatusTone.pending : null),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Row(
                          children: [
                            Flexible(
                              child: Text(
                                workspace.name,
                                style: theme.textTheme.bodyMedium?.copyWith(fontSize: 13, fontWeight: FontWeight.w600),
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                            if (workspace.pinned == true) ...[
                              const SizedBox(width: 4),
                              Icon(Icons.push_pin, size: 12, color: scheme.onSurfaceVariant),
                            ],
                            if (summary.unreadCount > 0) ...[
                              const SizedBox(width: 5),
                              UnreadBadge(count: summary.unreadCount),
                            ],
                          ],
                        ),
                        const SizedBox(height: 3),
                        Text(
                          summary.preview.isEmpty ? '还没有对话' : summary.preview,
                          style: theme.textTheme.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ],
                    ),
                  ),
                  // 始终挂着菜单钮只切 Offstage：卸载会让弹出的菜单丢 onSelected（PopupMenuButton 出值前判 mounted）
                  Offstage(
                    offstage: !showMenu,
                    child: PopupMenuButton<String>(
                      tooltip: '机器人操作',
                      iconSize: 16,
                      padding: EdgeInsets.zero,
                      style: compactMenuButtonStyle,
                      onSelected: (action) => handleBotAction(context, ref, workspace, action),
                      itemBuilder: (context) => botActionMenuItems(workspace),
                    ),
                  ),
                  if (!showMenu && summary.timeLabel.isNotEmpty)
                    Padding(
                      padding: EdgeInsets.only(left: 6, top: 2),
                      child: Text(summary.timeLabel, style: muted),
                    ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// 未读条数徽标（>99 显示 99+）
class UnreadBadge extends StatelessWidget {
  const UnreadBadge({required this.count, super.key});

  final int count;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Semantics(
      label: '未读 $count 条',
      child: Container(
        constraints: const BoxConstraints(minWidth: 16),
        height: 16,
        padding: const EdgeInsets.symmetric(horizontal: 4),
        decoration: BoxDecoration(color: scheme.error, borderRadius: BorderRadius.circular(8)),
        child: Center(
          child: Text(
            count > 99 ? '99+' : '$count',
            style: TextStyle(fontSize: 10, height: 1.1, fontWeight: FontWeight.w700, color: scheme.onError),
          ),
        ),
      ),
    );
  }
}
