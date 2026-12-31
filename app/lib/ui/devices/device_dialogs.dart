import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../client/dto_devices.dart';
import '../../state/devices_state.dart';
import '../common/fleet_dialog.dart';
import '../common/segmented_pill.dart';

// 与服务端 parseSshDestination 同款校验：alias、user@host、host:port、user@host:port、ssh://…
final _hostPattern = RegExp(r'^(ssh://)?([A-Za-z0-9][A-Za-z0-9_.-]{0,31}@)?[A-Za-z0-9][A-Za-z0-9_.-]{0,253}(:\d{1,5})?$');

/// 添加 SSH 设备：表单（对齐 orca / codex 连接页：主机或别名 + 用户名 + 端口 + 认证方式）→
/// 添加并连接 → 同一对话框转连接 / 自动安装进度（轮询设备状态直到 online / error）
Future<void> showAddDeviceDialog(BuildContext context, WidgetRef ref) async {
  final added = await showDialog<DeviceView>(context: context, builder: (context) => const _AddDeviceDialog());
  if (added == null || !context.mounted) return;
  await showDeviceSetupDialog(context, added.id);
}

/// 连接 / 自动安装进度弹窗：添加设备与从 ~/.ssh/config 导入共用
Future<void> showDeviceSetupDialog(BuildContext context, String deviceId) =>
    showDialog<void>(context: context, builder: (context) => _DeviceSetupDialog(deviceId: deviceId));

class _AddDeviceDialog extends ConsumerStatefulWidget {
  const _AddDeviceDialog();

  @override
  ConsumerState<_AddDeviceDialog> createState() => _AddDeviceDialogState();
}

class _AddDeviceDialogState extends ConsumerState<_AddDeviceDialog> {
  final _name = TextEditingController();
  final _host = TextEditingController();
  final _username = TextEditingController();
  final _port = TextEditingController();
  final _identityFile = TextEditingController();
  final _password = TextEditingController();
  final _dir = TextEditingController();
  String _auth = 'key';
  String? _error;
  bool _busy = false;

  @override
  void dispose() {
    _name.dispose();
    _host.dispose();
    _username.dispose();
    _port.dispose();
    _identityFile.dispose();
    _password.dispose();
    _dir.dispose();
    super.dispose();
  }

  String? _validate() {
    final host = _host.text.trim();
    if (!_hostPattern.hasMatch(host)) return '主机或别名格式不正确：支持 alias、user@host、host:port、ssh://user@host:port';
    final portText = _port.text.trim();
    if (portText.isNotEmpty) {
      final port = int.tryParse(portText);
      if (port == null || port < 1 || port > 65535) return 'SSH 端口须为 1–65535';
    }
    if (_auth == 'password' && _password.text.isEmpty) return '请选择密码登录时填写密码';
    return null;
  }

  Future<void> _submit() async {
    final error = _validate();
    if (error != null) {
      setState(() => _error = error);
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final device = await ref.read(devicesProvider.notifier).add(
        sshHost: _host.text.trim(),
        name: _name.text.trim().isEmpty ? null : _name.text.trim(),
        remoteDir: _dir.text.trim().isEmpty ? null : _dir.text.trim(),
        username: _username.text.trim().isEmpty ? null : _username.text.trim(),
        port: _port.text.trim().isEmpty ? null : int.parse(_port.text.trim()),
        authMethod: _auth == 'password' ? 'password' : (_identityFile.text.trim().isEmpty ? 'agent' : 'identity'),
        identityFile: _auth == 'key' && _identityFile.text.trim().isNotEmpty ? _identityFile.text.trim() : null,
        password: _auth == 'password' ? _password.text : null,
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
    final labelSmall = Theme.of(context).textTheme.labelSmall;
    return FleetDialog(
      title: '添加 SSH 设备',
      actions: [DialogPrimaryButton(label: '添加并连接', onPressed: _busy ? null : _submit)],
      child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        FieldBlock(label: '设备名称（可选）', child: TextField(controller: _name, decoration: const InputDecoration(hintText: '我的服务器'))),
        const SizedBox(height: 12),
        FieldBlock(
          label: '主机或别名（必填）',
          child: TextField(controller: _host, autofocus: true, decoration: const InputDecoration(hintText: 'server、deploy@server:2222、ssh://…')),
        ),
        Padding(
          padding: const EdgeInsets.only(top: 4),
          child: Text('~/.ssh/config 的 Host 别名，或 user@host:port；别名沿用 ssh 既有配置', style: labelSmall),
        ),
        const SizedBox(height: 12),
        Row(children: [
          Expanded(child: FieldBlock(label: '用户名（可选）', child: TextField(controller: _username, decoration: const InputDecoration(hintText: 'deploy')))),
          const SizedBox(width: 12),
          Expanded(child: FieldBlock(label: 'SSH 端口（可选）', child: TextField(controller: _port, keyboardType: TextInputType.number, decoration: const InputDecoration(hintText: '22')))),
        ]),
        const SizedBox(height: 12),
        FieldBlock(
          label: '认证方式',
          child: SegmentedPill<String>(
            height: 32,
            segments: const [PillSegment('key', '密钥'), PillSegment('password', '密码')],
            selected: _auth,
            onChanged: (value) => setState(() => _auth = value),
          ),
        ),
        if (_auth == 'key') ...[
          const SizedBox(height: 12),
          FieldBlock(label: '身份文件路径（可选）', child: TextField(controller: _identityFile, decoration: const InputDecoration(hintText: '~/.ssh/id_ed25519'))),
          Padding(
            padding: const EdgeInsets.only(top: 4),
            child: Text('留空走 SSH 代理与 ~/.ssh/config 既有配置；密钥须在服务所在机器上可读', style: labelSmall),
          ),
        ],
        if (_auth == 'password') ...[
          const SizedBox(height: 12),
          FieldBlock(label: '登录密码', child: TextField(controller: _password, obscureText: true, enableSuggestions: false, autocorrect: false)),
          Padding(
            padding: const EdgeInsets.only(top: 4),
            child: Text('密码仅保存于本机设备记录（0600），用于自动重连；不进命令行与日志', style: labelSmall),
          ),
        ],
        const SizedBox(height: 12),
        FieldBlock(label: '远端工作目录', child: TextField(controller: _dir, decoration: const InputDecoration(hintText: '~/work（添加机器人时的默认目录）'))),
        const SizedBox(height: 12),
        Text('添加后自动在远端安装 runner（~/.dsh-fleet/runner/），无需手动部署；空闲自动休眠，连接时自动唤醒，无需开机自启。', style: labelSmall),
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
