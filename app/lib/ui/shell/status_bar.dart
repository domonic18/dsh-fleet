import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../client/dto.dart';
import '../../state/app_state.dart';
import '../../state/timeline.dart';
import '../common/widgets.dart';

const double statusBarHeight = 24;

/// 底部状态栏（orca 式）：左侧本机工作台状态，右侧运行中 / 待确认计数（为 0 不显示）
class StatusBar extends ConsumerWidget {
  const StatusBar({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final counts = ref.watch(
      appStateProvider.select((state) {
        final data = state.value;
        if (data == null) return (running: 0, pending: 0);
        return (
          running: data.conversations.where((item) => item.status == ConversationStatus.running).length,
          pending: data.pendingRequests.values.fold(0, (sum, count) => sum + count),
        );
      }),
    );
    final muted = theme.textTheme.labelSmall?.copyWith(color: scheme.onSurfaceVariant);
    final divider = BorderSide(color: scheme.outlineVariant.withValues(alpha: 0.45), width: 0.5);
    return SizedBox(
      height: statusBarHeight,
      child: DecoratedBox(
        decoration: BoxDecoration(border: Border(top: divider)),
        child: Material(
          color: scheme.surfaceContainerLowest,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 10),
            child: Row(
              children: [
                const StatusDot.tone(StatusTone.ok),
                const SizedBox(width: 6),
                Text('本机工作台 · 监听 127.0.0.1', style: muted),
                const Spacer(),
                if (counts.running > 0) ...[
                  StatusDot.item(ItemStatus.running),
                  const SizedBox(width: 5),
                  Text('运行中 ${counts.running}', style: muted?.copyWith(color: scheme.onSurface)),
                ],
                if (counts.pending > 0) ...[
                  const SizedBox(width: 12),
                  StatusDot.item(ItemStatus.pending),
                  const SizedBox(width: 5),
                  Text('待确认 ${counts.pending}', style: muted?.copyWith(color: scheme.onSurface)),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}
