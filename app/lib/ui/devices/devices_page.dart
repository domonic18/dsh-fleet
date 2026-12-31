import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../client/dto.dart';
import '../../client/dto_devices.dart';
import '../../state/app_state.dart';
import '../../state/devices_state.dart';
import '../common/settings_kit.dart';
import 'device_actions.dart';
import 'device_dialogs.dart';

/// 图标栏「设备」页：本机卡（只读）+ 各 SSH 设备卡（状态 / 重连 / 重命名 / 移除）
class DevicesPage extends ConsumerWidget {
  const DevicesPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final scheme = Theme.of(context).colorScheme;
    final devices = ref.watch(devicesProvider);
    final workspaces = ref.watch(appStateProvider).value?.workspaces ?? const <WorkspaceRecord>[];
    int botCount(String? deviceId) => workspaces.where((workspace) => workspace.deviceId == deviceId).length;
    return SettingsPageBody(
      title: '设备',
      subtitle: '经 SSH 使用远程主机上的 Agent 与会话 · 远程只监听 127.0.0.1，唯一入口是 SSH 隧道',
      children: [
        Row(children: [
          const Spacer(),
          FilledButton.icon(onPressed: () => showAddDeviceDialog(context, ref), icon: const Icon(Icons.add, size: 18), label: const Text('添加设备')),
        ]),
        const SizedBox(height: 16),
        _DeviceCard(
          icon: Icons.computer_outlined,
          title: '这台电脑',
          subtitle: '本机 · ${botCount(null)} 个机器人',
          statusLabel: '在线',
          statusColor: scheme.primary,
        ),
        for (final device in devices.devices) ...[
          const SizedBox(height: 12),
          _SshDeviceCard(device: device, botCount: botCount(device.id)),
        ],
        if (!devices.loaded)
          Padding(
            padding: const EdgeInsets.all(24),
            child: Center(
              child: devices.error == null
                  ? const CircularProgressIndicator()
                  : Text('设备目录加载失败：${devices.error}', style: Theme.of(context).textTheme.bodySmall?.copyWith(color: scheme.error)),
            ),
          ),
        const SizedBox(height: 16),
        Text(
          'runner 随本机版本自动安装与升级，只写远端 ~/.dsh-fleet/runner/；按需唤醒、空闲自动休眠，无需开机自启；移除设备删程序，会话数据保留在远端。',
          style: Theme.of(context).textTheme.labelSmall?.copyWith(color: scheme.onSurfaceVariant),
        ),
      ],
    );
  }
}

class _SshDeviceCard extends ConsumerWidget {
  const _SshDeviceCard({required this.device, required this.botCount});

  final DeviceView device;
  final int botCount;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final scheme = Theme.of(context).colorScheme;
    final (label, color) = switch (device.status) {
      DeviceStatus.online => ('已连接 · $botCount 个机器人', scheme.primary),
      DeviceStatus.connecting => ('连接中…', scheme.primary),
      DeviceStatus.error => (device.detail ?? '连接失败', scheme.error),
      _ => ('离线 · 机器人列表为最后快照', scheme.onSurfaceVariant),
    };
    return _DeviceCard(
      icon: Icons.dns_outlined,
      title: '${device.name} · SSH',
      subtitle: '${device.sshTargetLabel} · ${device.remoteDir}',
      statusLabel: label,
      statusColor: color,
      busy: device.status == DeviceStatus.connecting,
      onReconnect: () => reconnectDeviceFlow(context, ref, device.id),
      onRename: () => renameDeviceFlow(context, ref, device),
      onRemove: () => removeDeviceFlow(context, ref, device),
    );
  }
}

class _DeviceCard extends StatelessWidget {
  const _DeviceCard({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.statusLabel,
    required this.statusColor,
    this.busy = false,
    this.onReconnect,
    this.onRename,
    this.onRemove,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final String statusLabel;
  final Color statusColor;
  final bool busy;
  final VoidCallback? onReconnect;
  final VoidCallback? onRename;
  final VoidCallback? onRemove;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Container(
      decoration: BoxDecoration(color: scheme.surfaceContainerLow, borderRadius: BorderRadius.circular(20)),
      padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 14),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Container(
            width: 40,
            height: 40,
            decoration: BoxDecoration(color: scheme.surfaceContainerHigh, borderRadius: BorderRadius.circular(12)),
            child: Icon(icon, size: 22, color: scheme.onSurfaceVariant),
          ),
          const SizedBox(width: 12),
          Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(title, style: theme.textTheme.titleSmall),
            Text(subtitle, style: theme.textTheme.bodySmall?.copyWith(color: scheme.onSurfaceVariant), overflow: TextOverflow.ellipsis),
          ])),
          if (onReconnect != null)
            IconButton(onPressed: onReconnect, icon: const Icon(Icons.refresh, size: 18), tooltip: '重连'),
          if (onRename != null || onRemove != null)
            PopupMenuButton<String>(
              tooltip: '设备操作',
              onSelected: (action) => action == 'rename' ? onRename?.call() : onRemove?.call(),
              itemBuilder: (context) => [
                if (onRename != null) const PopupMenuItem(value: 'rename', child: Text('重命名')),
                if (onRemove != null) const PopupMenuItem(value: 'remove', child: Text('移除设备')),
              ],
            ),
        ]),
        const SizedBox(height: 8),
        Row(children: [
          if (busy) const SizedBox(width: 12, height: 12, child: CircularProgressIndicator(strokeWidth: 1.5)) else Icon(Icons.circle, size: 7, color: statusColor),
          const SizedBox(width: 6),
          Expanded(child: Text(statusLabel, style: theme.textTheme.bodySmall?.copyWith(color: statusColor))),
        ]),
      ]),
    );
  }
}
