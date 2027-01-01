import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../client/dto_im.dart';
import '../../client/im_api.dart';
import '../../state/im_state.dart';
import '../common/fleet_dialog.dart';
import '../common/notices.dart';

Future<void> showFeishuConnectDialog(BuildContext context) {
  return showDialog<void>(context: context, builder: (_) => const FeishuConnectDialog());
}

/// 扫码连接飞书（新建或选择已有应用）：二维码 + 倒计时 + 按服务端间隔轮询；Lark 国际版自动改轮询域名
class FeishuConnectDialog extends ConsumerStatefulWidget {
  const FeishuConnectDialog({
    super.key,
    this.beginRegister = beginFeishuRegister,
    this.pollRegister = pollFeishuRegister,
  });

  // 单测注入假注册流程，避免走 HTTP
  final Future<ImRegisterBegin> Function() beginRegister;
  final Future<ImRegisterOutcome> Function() pollRegister;

  @override
  ConsumerState<FeishuConnectDialog> createState() => _FeishuConnectDialogState();
}

class _FeishuConnectDialogState extends ConsumerState<FeishuConnectDialog> {
  ImRegisterBegin? _begin;
  ImRegisterOutcome? _done;
  String? _error;
  Timer? _pollTimer;
  Timer? _tickTimer;
  bool _polling = false;
  int _remainSec = 0;

  @override
  void initState() {
    super.initState();
    Future.microtask(_start);
  }

  @override
  void dispose() {
    _pollTimer?.cancel();
    _tickTimer?.cancel();
    super.dispose();
  }

  Future<void> _start() async {
    _pollTimer?.cancel();
    _tickTimer?.cancel();
    setState(() {
      _begin = null;
      _done = null;
      _error = null;
    });
    try {
      final begin = await widget.beginRegister();
      if (!mounted) return;
      setState(() {
        _begin = begin;
        _remainSec = ((begin.expiresAt - DateTime.now().millisecondsSinceEpoch) / 1000).ceil();
      });
      _pollTimer = Timer.periodic(Duration(seconds: begin.intervalSec), (_) => _poll());
      _tickTimer = Timer.periodic(const Duration(seconds: 1), (_) {
        if (!mounted) return;
        setState(() => _remainSec = ((_begin?.expiresAt ?? 0) - DateTime.now().millisecondsSinceEpoch) ~/ 1000);
      });
    } catch (error) {
      if (!mounted) return;
      setState(() => _error = '$error');
    }
  }

  Future<void> _poll() async {
    if (_polling || _done != null) return;
    _polling = true;
    try {
      final outcome = await widget.pollRegister();
      if (!mounted) return;
      if (outcome.status == ImRegisterStatus.pending) return;
      _pollTimer?.cancel();
      _tickTimer?.cancel();
      if (outcome.status == ImRegisterStatus.completed) {
        unawaited(ref.read(imProvider.notifier).refresh());
      }
      setState(() => _done = outcome);
    } catch (error) {
      // 一次轮询失败（网络抖动）不致命：留在二维码上继续等
      if (!mounted) return;
      setState(() => _error = '$error');
    } finally {
      _polling = false;
    }
  }

  bool get _expired => _begin != null && _remainSec <= 0 && _done == null;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final done = _done;
    final begin = _begin;
    if (done != null && done.status == ImRegisterStatus.completed) {
      return FleetDialog(
        title: '连接飞书',
        actions: [DialogPrimaryButton(label: '完成', onPressed: () => Navigator.of(context).pop())],
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(Icons.check_circle_outline, size: 28, color: scheme.primary),
                const SizedBox(width: 12),
                Expanded(child: Text('已连接 ${done.botName ?? '飞书机器人'}', style: theme.textTheme.titleSmall)),
              ],
            ),
            const SizedBox(height: 10),
            Text(
              '扫码账号：${done.ownerName ?? '未知'}${done.tenantName == null ? '' : ' · ${done.tenantName}'}',
              style: theme.textTheme.bodySmall,
            ),
            const SizedBox(height: 14),
            Text(
              '下一步：绑定一个对话。在对话右上角 ⋯ 菜单里点「绑定飞书」，把配对码 pair NNNNNN 发到机器人的私聊里，就可以直接发指令了。',
              style: theme.textTheme.bodySmall?.copyWith(height: 1.6),
            ),
          ],
        ),
      );
    }
    return FleetDialog(
      title: '连接飞书',
      actions: [
        DialogCancelButton(label: '关闭'),
        if (_error != null || _expired || done != null)
          DialogPrimaryButton(label: '重新开始', onPressed: _start)
        else ...[
          OutlinedButton(
            onPressed: begin == null
                ? null
                : () async {
                    await Clipboard.setData(ClipboardData(text: begin.verificationUrl));
                    if (context.mounted) showNotice(context, '验证链接已复制');
                  },
            style: OutlinedButton.styleFrom(
              minimumSize: const Size.fromHeight(46),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
            ),
            child: const Text('复制链接'),
          ),
          DialogPrimaryButton(
            label: '在浏览器中打开',
            onPressed: begin == null
                ? null
                : () => launchUrl(Uri.parse(begin.verificationUrl), mode: LaunchMode.externalApplication),
          ),
        ],
      ],
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          Text('用飞书 App 扫码：可新建机器人，也可选择已有应用', style: theme.textTheme.bodySmall, textAlign: TextAlign.center),
          const SizedBox(height: 16),
          Center(
            child: Container(
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(color: scheme.inverseSurface, borderRadius: BorderRadius.circular(12)),
              child: begin == null
                  ? const SizedBox(width: 156, height: 156, child: Center(child: CircularProgressIndicator()))
                  : QrImageView(
                      data: begin.verificationUrl,
                      size: 156,
                      backgroundColor: scheme.inverseSurface,
                      eyeStyle: QrEyeStyle(eyeShape: QrEyeShape.square, color: scheme.surface),
                      dataModuleStyle: QrDataModuleStyle(
                        dataModuleShape: QrDataModuleShape.square,
                        color: scheme.surface,
                      ),
                    ),
            ),
          ),
          const SizedBox(height: 14),
          Text(
            _expired
                ? '二维码已过期，点「重新开始」换一张'
                : done?.message ??
                      (_begin == null
                          ? '正在获取二维码…'
                          : '等待扫码 · ${_remainSec ~/ 60}:${(_remainSec % 60).toString().padLeft(2, '0')} 后过期'),
            style: theme.textTheme.bodySmall?.copyWith(
              color: _expired || done != null ? scheme.error : scheme.onSurfaceVariant,
            ),
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: 8),
          Text(
            '只申请发消息、更新消息、收私聊消息三项权限与私聊消息事件（Lark 国际版自动识别）。选择已有应用会合并这些权限并把事件订阅切为长连接，需在页面确认发布；建议选专用机器人，避免影响正在运行的业务。${_error == null ? '' : '\n$_error'}',
            style: theme.textTheme.labelSmall?.copyWith(color: scheme.onSurfaceVariant, height: 1.5),
            textAlign: TextAlign.center,
          ),
        ],
      ),
    );
  }
}
