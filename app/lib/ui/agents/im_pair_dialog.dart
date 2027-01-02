import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../client/api.dart';
import '../../client/dto.dart';
import '../../client/dto_im.dart';
import '../../state/im_state.dart';
import '../../state/shell_nav.dart';
import '../common/fleet_dialog.dart';
import '../common/notices.dart';

const _bypassModes = {'bypassPermissions', 'full-access'};

Future<void> showImPairDialog(BuildContext context, ConversationRecord conversation, {String channel = 'feishu'}) {
  return showDialog<void>(
    context: context,
    builder: (_) => ImPairDialog(conversation: conversation, channel: channel),
  );
}

/// 对话 ↔ 飞书私聊的配对：给配对码、倒计时、轮询绑定结果；已绑定则展示绑定信息并可解绑。
/// 菜单项始终可点，不能绑的原因（通道未连接 / 提权模式）在对话框里说明
class ImPairDialog extends ConsumerStatefulWidget {
  const ImPairDialog({required this.conversation, required this.channel, super.key});

  final ConversationRecord conversation;
  final String channel;

  @override
  ConsumerState<ImPairDialog> createState() => _ImPairDialogState();
}

class _ImPairDialogState extends ConsumerState<ImPairDialog> {
  ImPairTicket? _ticket;
  String? _error;
  Timer? _pollTimer;
  Timer? _tickTimer;
  int _remainSec = 0;
  bool _polling = false;
  bool _started = false;
  ProviderSubscription<ImState>? _subscription;

  @override
  void initState() {
    super.initState();
    // 通道已连接且未绑定时直接给配对码，少一次点击。
    // 首次打开时通道目录可能还没拉到：订阅状态，条件第一次成立才生成，而不是抢在刷新前读一次
    _subscription = ref.listenManual(imProvider, (_, next) {
      if (_started || _bypassModes.contains(widget.conversation.permissionMode)) return;
      if (next.byId(widget.channel)?.configured != true) return;
      if (next.bindingFor(widget.conversation.id, channel: widget.channel) != null) return;
      _started = true;
      _begin();
    }, fireImmediately: true);
  }

  @override
  void dispose() {
    _subscription?.close();
    _pollTimer?.cancel();
    _tickTimer?.cancel();
    super.dispose();
  }

  Future<void> _begin() async {
    _pollTimer?.cancel();
    _tickTimer?.cancel();
    setState(() {
      _ticket = null;
      _error = null;
    });
    try {
      final ticket = await ref.read(imProvider.notifier).beginPair(widget.conversation.id, channel: widget.channel);
      if (!mounted) return;
      setState(() {
        _ticket = ticket;
        _remainSec = ((ticket.expiresAt - DateTime.now().millisecondsSinceEpoch) / 1000).ceil();
      });
      _pollTimer = Timer.periodic(const Duration(seconds: 3), (_) => _poll());
      _tickTimer = Timer.periodic(const Duration(seconds: 1), (_) {
        if (!mounted) return;
        setState(() => _remainSec = ((ticket.expiresAt - DateTime.now().millisecondsSinceEpoch) / 1000) ~/ 1000);
      });
    } catch (error) {
      if (!mounted) return;
      setState(() => _error = error is ApiException ? error.message : '$error');
    }
  }

  Future<void> _poll() async {
    if (_polling) return;
    _polling = true;
    try {
      await ref.read(imProvider.notifier).refresh();
      if (!mounted) return;
      if (ref.read(imProvider).bindingFor(widget.conversation.id, channel: widget.channel) != null) {
        _pollTimer?.cancel();
        _tickTimer?.cancel();
      }
    } finally {
      _polling = false;
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final im = ref.watch(imProvider);
    final channel = im.byId(widget.channel);
    final binding = im.bindingFor(widget.conversation.id, channel: widget.channel);
    final bypass = widget.conversation.permissionMode;
    final modeBlocked = bypass != null && _bypassModes.contains(bypass);

    if (binding != null) {
      return FleetDialog(
        title: '绑定${widget.channel == 'feishu' ? '飞书' : widget.channel}',
        actions: [
          DialogCancelButton(label: '关闭'),
          DialogPrimaryButton(
            label: '解绑',
            onPressed: () async {
              await ref.read(imProvider.notifier).unbind(widget.conversation.id, channel: widget.channel);
              if (context.mounted) Navigator.of(context).pop();
            },
          ),
        ],
        child: Text(
          '这个对话已绑定到飞书私聊。在飞书里直接发指令即可；要换绑到别的对话，先在飞书里发新的配对码，或在这里解绑。',
          style: theme.textTheme.bodySmall?.copyWith(height: 1.6),
        ),
      );
    }

    final blocked = channel?.configured != true || modeBlocked;
    return FleetDialog(
      title: '绑定${widget.channel == 'feishu' ? '飞书' : widget.channel}',
      actions: [
        DialogCancelButton(label: '关闭'),
        if (channel?.configured != true)
          DialogPrimaryButton(
            label: '去设置连接',
            onPressed: () {
              ref.read(shellPageProvider.notifier).select(ShellPage.settings);
              ref.read(settingsSectionProvider.notifier).select(SettingsSection.im);
              Navigator.of(context).pop();
            },
          )
        else if (modeBlocked || _error != null || _ticket == null)
          DialogPrimaryButton(label: '重新生成配对码', onPressed: modeBlocked ? null : _begin)
        else
          DialogPrimaryButton(
            label: '复制配对消息',
            onPressed: () async {
              await Clipboard.setData(ClipboardData(text: 'pair ${_ticket?.code ?? ''}'));
              if (context.mounted) showNotice(context, '已复制 pair 消息，到飞书私聊里粘贴发送');
            },
          ),
      ],
      child: blocked
          ? Text(
              modeBlocked
                  ? '这个对话的权限模式是 $bypass，会跳过全部审批，IM 通道不允许绑定或发指令。请先在对话配置里改成其它模式。'
                  : '飞书通道还没连接。先到「设置 › IM 通道」扫码创建应用并连接，再来绑定对话。',
              style: theme.textTheme.bodySmall?.copyWith(height: 1.6),
            )
          : _ticket == null
          ? Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('为这个对话生成一枚配对码，然后在飞书私聊里发给机器人。', style: theme.textTheme.bodySmall?.copyWith(height: 1.6)),
                if (_error != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: Text(_error!, style: theme.textTheme.bodySmall?.copyWith(color: scheme.error)),
                  ),
              ],
            )
          : Column(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                Text('在飞书里打开与 ${channel?.botName ?? '机器人'} 的私聊，发送：', style: theme.textTheme.bodySmall),
                const SizedBox(height: 12),
                SelectableText(
                  'pair ${_ticket?.code}',
                  style: theme.textTheme.headlineSmall?.copyWith(
                    fontSize: 24,
                    fontWeight: FontWeight.w600,
                    letterSpacing: 1.2,
                  ),
                ),
                const SizedBox(height: 12),
                Text(
                  _remainSec <= 0
                      ? '配对码已过期，点「重新生成配对码」换一枚'
                      : '等待绑定 · ${_remainSec ~/ 60}:${(_remainSec % 60).toString().padLeft(2, '0')} 后过期，每 3 秒自动检查',
                  style: theme.textTheme.labelSmall?.copyWith(
                    color: _remainSec <= 0 ? scheme.error : scheme.onSurfaceVariant,
                  ),
                  textAlign: TextAlign.center,
                ),
              ],
            ),
    );
  }
}
