import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../client/dto_im.dart';
import '../../state/im_state.dart';
import '../common/settings_kit.dart';
import 'im_connect_dialog.dart';
import 'im_detail_dialog.dart';

/// 设置 › IM 通道：连接器行（图标 / 名称 / 状态 / 连接或详情）。v1 只有飞书私聊
class ImSection extends ConsumerWidget {
  const ImSection({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final im = ref.watch(imProvider);
    return SettingsPageBody(
      title: 'IM 通道',
      subtitle: '在飞书里给本机对话发指令，回合状态与答复同步回飞书 · 只认扫码人的私聊，且只能驱动已绑定的对话',
      children: [
        const SettingsGroupTitle('连接器'),
        SettingsGroupCard(
          footnote: '密钥只交给本机 lark-cli 的独立 profile（fleet-<appId>）：fleet 不落盘、不碰你已有的 profile。群聊与其它 IM 暂未开放。',
          children: [
            for (final channel in im.channels) _ConnectorRow(channel),
            if (im.channels.isEmpty)
              Padding(
                padding: const EdgeInsets.all(20),
                child: Center(
                  child: im.loaded || im.error != null
                      ? Text(
                          '通道目录加载失败：${im.error ?? '未知错误'}',
                          style: theme.textTheme.bodySmall?.copyWith(color: scheme.error),
                        )
                      : const CircularProgressIndicator(),
                ),
              ),
          ],
        ),
        const SizedBox(height: 16),
        Text(
          '怎么用：① 连接飞书 → ② 在对话右上角 ⋯ 菜单点「绑定飞书」拿到配对码 → ③ 在飞书私聊里把 pair NNNNNN 发给机器人 → ④ 直接发指令。'
          '回合中需要审批时按提示回复编号，发「停止」取消回合。',
          style: theme.textTheme.labelSmall?.copyWith(color: scheme.onSurfaceVariant, height: 1.6),
        ),
      ],
    );
  }
}

class _ConnectorRow extends ConsumerWidget {
  const _ConnectorRow(this.channel);

  final ImChannel channel;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final scheme = Theme.of(context).colorScheme;
    final identity = [channel.botName, channel.ownerName].nonNulls.join(' · ');
    final (subtitle, color) = switch (channel.state) {
      ImChannelState.unconfigured => ('扫码新建或选已有飞书机器人，密钥留在本机', scheme.onSurfaceVariant),
      ImChannelState.online => ('已连接${identity.isEmpty ? '' : ' · $identity'}', scheme.primary),
      ImChannelState.connecting => ('连接中…', scheme.primary),
      ImChannelState.error => (channel.detail ?? '连接失败', scheme.error),
      ImChannelState.unknown => ('状态未知', scheme.onSurfaceVariant),
    };
    return SettingsRow(
      leading: Container(
        width: 32,
        height: 32,
        decoration: BoxDecoration(color: scheme.surfaceContainerHigh, borderRadius: BorderRadius.circular(10)),
        child: Icon(Icons.forum_outlined, size: 18, color: scheme.primary),
      ),
      title: channel.label,
      subtitle: subtitle,
      subtitleColor: color,
      trailing: TextButton(
        onPressed: () => channel.configured ? showFeishuDetailDialog(context) : showFeishuConnectDialog(context),
        child: Text(channel.configured ? '详情' : '连接'),
      ),
    );
  }
}
