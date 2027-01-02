import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../client/dto_im.dart';
import '../../state/im_state.dart';
import '../common/fleet_dialog.dart';
import '../common/guard.dart';

Future<void> showFeishuDetailDialog(BuildContext context) {
  return showDialog<void>(context: context, builder: (_) => const FeishuDetailDialog());
}

/// 连接器详情：状态 / 机器人与扫码账号 / 已绑定对话（可解绑）/ 如何提问 / 断开连接
class FeishuDetailDialog extends ConsumerWidget {
  const FeishuDetailDialog({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final im = ref.watch(imProvider);
    final channel = im.byId('feishu');
    final bindings = [
      for (final binding in im.bindings)
        if (binding.channel == 'feishu') binding,
    ];
    return FleetDialog(
      title: '飞书连接器',
      actions: [
        OutlinedButton(
          onPressed: () => _disconnect(context, ref),
          style: OutlinedButton.styleFrom(
            minimumSize: const Size.fromHeight(46),
            foregroundColor: scheme.error,
            side: BorderSide(color: scheme.outlineVariant),
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
          ),
          child: const Text('断开连接'),
        ),
        DialogPrimaryButton(label: '完成', onPressed: () => Navigator.of(context).pop()),
      ],
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _InfoRow(
            label: '状态',
            value: _statusText(channel),
            color: channel?.state == ImChannelState.error ? scheme.error : scheme.primary,
          ),
          _InfoRow(label: '机器人', value: channel?.botName ?? '—'),
          _InfoRow(label: '扫码账号', value: channel?.ownerName ?? channel?.ownerId ?? '—'),
          const SizedBox(height: 18),
          Text('已绑定的对话', style: theme.textTheme.titleSmall),
          const SizedBox(height: 8),
          if (bindings.isEmpty)
            Text(
              '还没有绑定：在对话右上角 ⋯ 菜单里点「绑定飞书」。',
              style: theme.textTheme.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
            ),
          for (final binding in bindings)
            Padding(
              padding: const EdgeInsets.only(bottom: 6),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      binding.missing
                          ? '${binding.title.isEmpty ? '未命名对话' : binding.title}（对话已删除）'
                          : (binding.title.isEmpty ? '未命名对话' : binding.title),
                      style: theme.textTheme.bodySmall,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  TextButton(
                    onPressed: () =>
                        guardApi(context, () => ref.read(imProvider.notifier).unbind(binding.conversationId)),
                    child: const Text('解绑'),
                  ),
                ],
              ),
            ),
          const SizedBox(height: 12),
          Text(
            '如何提问：私聊直接发指令；需要审批时按提示回复编号，提问也可以直接输入答案；发「停止」取消回合。'
            '只有扫码人的私聊会被处理，群消息与他人消息一律忽略。',
            style: theme.textTheme.labelSmall?.copyWith(color: scheme.onSurfaceVariant, height: 1.6),
          ),
        ],
      ),
    );
  }

  String _statusText(ImChannel? channel) => switch (channel?.state) {
    ImChannelState.online => '已连接',
    ImChannelState.connecting => '连接中…',
    ImChannelState.error => channel?.detail ?? '连接失败',
    ImChannelState.unconfigured => '未连接',
    _ => '未知',
  };

  Future<void> _disconnect(BuildContext context, WidgetRef ref) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('断开飞书连接？'),
        content: const Text('会停止事件消费，并移除 fleet 创建的 lark-cli profile（不碰你已有的 profile，也不删除飞书里的应用）。已绑定的对话会保留绑定记录。'),
        actions: [
          TextButton(onPressed: () => Navigator.of(dialogContext).pop(false), child: const Text('取消')),
          FilledButton(onPressed: () => Navigator.of(dialogContext).pop(true), child: const Text('断开')),
        ],
      ),
    );
    if (confirmed != true || !context.mounted) return;
    await guardApi(context, () => ref.read(imProvider.notifier).disconnect());
  }
}

class _InfoRow extends StatelessWidget {
  const _InfoRow({required this.label, required this.value, this.color});

  final String label;
  final String value;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 84,
            child: Text(label, style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant)),
          ),
          Expanded(
            child: SelectableText(value, style: theme.textTheme.bodySmall?.copyWith(color: color)),
          ),
        ],
      ),
    );
  }
}
