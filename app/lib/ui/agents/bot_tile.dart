import 'package:material_ui/material_ui.dart';

import '../common/widgets.dart';
import 'bot_overview.dart';

/// 飞书式机器人消息行：头像（带运行/待确认状态点）+ 名称 +「机器人」标签 + 预览 + 时间 + 未读
class BotTile extends StatelessWidget {
  const BotTile({required this.summary, required this.selected, required this.onTap, super.key});

  final BotSummary summary;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final workspace = summary.workspace;
    final mutedStyle = theme.textTheme.labelSmall?.copyWith(color: scheme.onSurfaceVariant);
    final filled = selected ? scheme.primary.withValues(alpha: 0.14) : scheme.surface.withValues(alpha: 0);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 1),
      child: Material(
        color: filled,
        borderRadius: BorderRadius.circular(10),
        child: InkWell(
          borderRadius: BorderRadius.circular(10),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(10, 9, 10, 9),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _BotAvatar(running: summary.running, pending: summary.pending),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: Row(
                              children: [
                                Flexible(
                                  child: Text(
                                    workspace.name,
                                    style: theme.textTheme.bodyMedium?.copyWith(fontSize: 13.5, fontWeight: FontWeight.w600),
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                ),
                                const SizedBox(width: 5),
                                const _BotTag(),
                                if (workspace.pinned == true) ...[
                                  const SizedBox(width: 4),
                                  Icon(Icons.push_pin, size: 12, color: scheme.onSurfaceVariant),
                                ],
                              ],
                            ),
                          ),
                          if (summary.timeLabel.isNotEmpty) ...[
                            const SizedBox(width: 6),
                            Text(summary.timeLabel, style: mutedStyle),
                          ],
                        ],
                      ),
                      const SizedBox(height: 3),
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              summary.preview.isEmpty ? '还没有对话' : summary.preview,
                              style: theme.textTheme.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                          if (summary.unreadCount > 0) ...[
                            const SizedBox(width: 6),
                            _UnreadBadge(count: summary.unreadCount),
                          ],
                        ],
                      ),
                    ],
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

class _BotAvatar extends StatelessWidget {
  const _BotAvatar({required this.running, required this.pending});

  final bool running;
  final bool pending;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final status = running ? 'running' : (pending ? 'pending' : null);
    return SizedBox(
      width: 40,
      height: 40,
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          Container(
            width: 40,
            height: 40,
            decoration: BoxDecoration(color: scheme.primaryContainer, shape: BoxShape.circle),
            child: Icon(Icons.smart_toy_outlined, size: 20, color: scheme.onPrimaryContainer),
          ),
          if (status != null)
            Positioned(
              right: -1,
              bottom: -1,
              child: Container(
                padding: const EdgeInsets.all(2),
                decoration: BoxDecoration(color: scheme.surfaceContainerLowest, shape: BoxShape.circle),
                child: StatusDot(status),
              ),
            ),
        ],
      ),
    );
  }
}

class _BotTag extends StatelessWidget {
  const _BotTag();

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 1),
      decoration: BoxDecoration(color: scheme.primaryContainer, borderRadius: BorderRadius.circular(4)),
      child: Text(
        '机器人',
        style: TextStyle(fontSize: 9.5, height: 1.3, fontWeight: FontWeight.w600, color: scheme.onPrimaryContainer),
      ),
    );
  }
}

class _UnreadBadge extends StatelessWidget {
  const _UnreadBadge({required this.count});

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
