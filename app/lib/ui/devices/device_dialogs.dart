import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../client/dto_devices.dart';
import '../../state/devices_state.dart';
import '../common/fleet_dialog.dart';

final _aliasPattern = RegExp(r'^[A-Za-z0-9][A-Za-z0-9_.-]{0,63}$');

/// 添加 SSH 设备：表单 → 添加并连接 → 同一对话框转连接 / 自动安装进度（轮询设备状态直到 online / error）
Future<void> showAddDeviceDialog(BuildContext context, WidgetRef ref) async {
  final added = await showDialog<DeviceView>(context: context, builder: (context) => const _AddDeviceDialog());
  if (added == null || !context.mounted) return;
  await showDialog<void>(context: context, builder: (context) => _DeviceSetupDialog(deviceId: added.id));
}

class _AddDeviceDialog extends ConsumerStatefulWidget {
  const _AddDeviceDialog();

  @override
  ConsumerState<_AddDeviceDialog> createState() => _AddDeviceDialogState();
}

class _AddDeviceDialogState extends ConsumerState<_AddDeviceDialog> {
  final _name = TextEditingController();
  final _host = TextEditingController();
  final _dir = TextEditingController();
  String? _error;
  bool _busy = false;

  @override
  void dispose() {
    _name.dispose();
    _host.dispose();
    _dir.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    final host = _host.text.trim();
    if (!_aliasPattern.hasMatch(host)) {
      setState(() => _error = 'SSH 别名须为 ~/.ssh/config 的 Host 名（字母数字开头，可含 . _ -）');
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final device = await ref.read(devicesProvider.notifier).add(
        sshHost: host,
        name: _name.text.trim().isEmpty ? null : _name.text.trim(),
        remoteDir: _dir.text.trim().isEmpty ? null : _dir.text.trim(),
      );
      if (mounted) Navigator.pop(context, device);
    } catch (error) {
      if (mounted) {
        setState(() {
          _busy = false;
          _error = '$error';
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return FleetDialog(
      title: '添加 SSH 设备',
      actions: [DialogPrimaryButton(label: '添加并连接', onPressed: _busy ? null : _submit)],
      child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        FieldBlock(label: '设备名称（可选）', child: TextField(controller: _name, decoration: const InputDecoration(hintText: '家里的服务器'))),
        const SizedBox(height: 12),
        FieldBlock(label: 'SSH 别名（必填）', child: TextField(controller: _host, autofocus: true, decoration: const InputDecoration(hintText: 'nas'))),
        Padding(
          padding: const EdgeInsets.only(top: 4),
          child: Text('~/.ssh/config 里的 Host 名；密钥走 ssh agent，不填密码、不入库', style: Theme.of(context).textTheme.labelSmall),
        ),
        const SizedBox(height: 12),
        FieldBlock(label: '远端工作目录', child: TextField(controller: _dir, decoration: const InputDecoration(hintText: '~/work（添加机器人时的默认目录）'))),
        const SizedBox(height: 12),
        Text('添加后自动在远端安装 runner（~/.dsh-fleet/runner/），无需手动部署；空闲自动休眠，连接时自动唤醒，无需开机自启。', style: Theme.of(context).textTheme.labelSmall),
        if (_error != null) Padding(padding: const EdgeInsets.only(top: 8), child: Text(_error!, style: TextStyle(color: Theme.of(context).colorScheme.error, fontSize: 12))),
      ]),
    );
  }
}

class _DeviceSetupDialog extends ConsumerWidget {
  const _DeviceSetupDialog({required this.deviceId});

  final String deviceId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final device = ref.watch(devicesProvider.select((state) => state.byId(deviceId)));
    final theme = Theme.of(context);
    if (device == null) return const SizedBox.shrink();
    final done = device.status == DeviceStatus.online;
    final failed = device.status == DeviceStatus.error || device.status == DeviceStatus.offline;
    return FleetDialog(
      title: '正在设置「${device.name}」',
      actions: [
        if (failed) DialogPrimaryButton(label: '重试', onPressed: () => ref.read(devicesProvider.notifier).reconnect(device.id)) else DialogPrimaryButton(label: done ? '完成' : '取消', onPressed: () => Navigator.pop(context)),
      ],
      child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(children: [
          if (done)
            Icon(Icons.check_circle_outline, color: theme.colorScheme.primary, size: 18)
          else if (failed)
            Icon(Icons.error_outline, color: theme.colorScheme.error, size: 18)
          else
            const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2)),
          const SizedBox(width: 10),
          Expanded(child: Text(switch (device.status) {
            DeviceStatus.online => '已连接，runner 就绪',
            DeviceStatus.connecting => device.detail ?? '建立 SSH 连接…',
            DeviceStatus.error => device.detail ?? '连接失败',
            _ => device.detail ?? '设备离线',
          })),
        ]),
        const SizedBox(height: 10),
        Text('自动进行，通常十几秒；失败可重试。升级已有设备时不打断正在跑的回合。', style: theme.textTheme.labelSmall),
      ]),
    );
  }
}
