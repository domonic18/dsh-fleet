import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../client/dto.dart';
import '../../client/dto_devices.dart';
import '../../state/app_state.dart';
import '../../state/devices_state.dart';
import '../common/guard.dart';
import '../common/settings_kit.dart';
import 'device_actions.dart';
import 'device_dialogs.dart';

/// 图标栏「设备」页（对齐 orca 远程主机设置）：此电脑卡 + SSH 远程主机区——
/// 来自 ~/.ssh/config 的只读组（一键添加为设备）与在 fleet 中添加的受管设备组（连接 / 断开 / ⋯）
class DevicesPage extends ConsumerWidget {
  const DevicesPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final devices = ref.watch(devicesProvider);
    final config = ref.watch(sshConfigProvider);
    final workspaces = ref.watch(appStateProvider).value?.workspaces ?? const <WorkspaceRecord>[];
    final botCount = workspaces.where((workspace) => workspace.deviceId == null).length;
    final unadded = [
      for (final entry in config.value ?? const <SshConfigEntry>[])
        if (!entry.added) entry,
    ];
    return SettingsPageBody(
      title: '设备',
      subtitle: '经 SSH 使用远程主机上的 Agent 与会话 · 远程只监听 127.0.0.1，唯一入口是 SSH 隧道',
      children: [
        Text('此电脑', style: theme.textTheme.labelSmall?.copyWith(color: scheme.onSurfaceVariant)),
        const SizedBox(height: 8),
        _HostGroupCard(
          children: [
            _HostRow(name: '这台电脑', meta: '本机 · $botCount 个机器人', statusLabel: '在线', statusColor: scheme.primary),
          ],
        ),
        const SizedBox(height: 20),
        Row(
          children: [
            Text('SSH 远程主机', style: theme.textTheme.titleSmall),
            const Spacer(),
            OutlinedButton.icon(
              onPressed: () => ref.invalidate(sshConfigProvider),
              icon: const Icon(Icons.sync, size: 16),
              label: const Text('同步 ~/.ssh/config'),
            ),
            const SizedBox(width: 8),
            FilledButton.icon(
              onPressed: () => showAddDeviceDialog(context),
              icon: const Icon(Icons.add, size: 18),
              label: const Text('添加主机'),
            ),
          ],
        ),
        const SizedBox(height: 4),
        Text(
          '通过 SSH 在已有机器上处理文件、Agent 与工作区',
          style: theme.textTheme.labelSmall?.copyWith(color: scheme.onSurfaceVariant),
        ),
        const SizedBox(height: 12),
        if (unadded.isNotEmpty) ...[
          _HostGroupCard(
            label: '来自 ~/.ssh/config · ${unadded.length}（只读）',
            children: [
              for (final entry in unadded)
                _HostRow(
                  name: entry.alias,
                  meta: '${entry.targetLabel}${entry.identityFile == null ? '' : ' · ${entry.identityFile}'}',
                  action: TextButton(
                    onPressed: () => _importHost(context, ref, entry.alias),
                    child: const Text('添加为设备'),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 12),
        ],
        if (devices.devices.isNotEmpty)
          _HostGroupCard(
            label: '在 fleet 中添加 · ${devices.devices.length}',
            children: [for (final device in devices.devices) _ManagedHostRow(device: device)],
          ),
        if (config.hasError)
          Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: Text(
              '读取 ~/.ssh/config 失败：${config.error}',
              style: theme.textTheme.bodySmall?.copyWith(color: scheme.error),
            ),
          ),
        if (devices.loaded && devices.devices.isEmpty && unadded.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 12),
            child: Text(
              '还没有远程主机：点「添加主机」手动添加，或「同步 ~/.ssh/config」导入已有别名。',
              style: theme.textTheme.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
            ),
          ),
        if (!devices.loaded)
          Padding(
            padding: const EdgeInsets.all(24),
            child: Center(
              child: devices.error == null
                  ? const CircularProgressIndicator()
                  : Text('设备目录加载失败：${devices.error}', style: theme.textTheme.bodySmall?.copyWith(color: scheme.error)),
            ),
          ),
        const SizedBox(height: 16),
        Text(
          '「同步 ~/.ssh/config」只读导入 Host 别名 / 用户名 / 端口 / 身份文件，不改写原文件；添加为设备后自动安装 runner（~/.dsh-fleet/runner/），'
          '按需唤醒、空闲自动休眠，无需开机自启；移除设备只删本机记录，远端 runner 与会话数据保留。',
          style: theme.textTheme.labelSmall?.copyWith(color: scheme.onSurfaceVariant),
        ),
      ],
    );
  }

  Future<void> _importHost(BuildContext context, WidgetRef ref, String alias) async {
    DeviceView? device;
    final ok = await guardApi(context, () async {
      device = await ref.read(devicesProvider.notifier).add(sshHost: alias);
    });
    if (!ok || device == null || !context.mounted) return;
    ref.invalidate(sshConfigProvider);
    await showDeviceSetupDialog(context, device!.id);
  }
}

class _ManagedHostRow extends ConsumerWidget {
  const _ManagedHostRow({required this.device});

  final DeviceView device;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final scheme = Theme.of(context).colorScheme;
    final (label, color) = switch (device.status) {
      DeviceStatus.online => ('已连接', scheme.primary),
      DeviceStatus.connecting => ('连接中…', scheme.primary),
      DeviceStatus.error => (device.detail ?? '连接失败', scheme.error),
      _ => ('离线 · 机器人列表为最后快照', scheme.onSurfaceVariant),
    };
    return _HostRow(
      name: device.name,
      meta: '${device.sshTargetLabel} · ${device.remoteDir}',
      statusLabel: label,
      statusColor: color,
      busy: device.status == DeviceStatus.connecting,
      action: TextButton(
        onPressed: device.status == DeviceStatus.connecting
            ? null
            : () => device.online
                  ? guardApi(context, () => ref.read(devicesProvider.notifier).disconnect(device.id))
                  : reconnectDeviceFlow(context, ref, device.id),
        child: Text(
          device.online
              ? '断开连接'
              : device.status == DeviceStatus.connecting
              ? '连接中…'
              : '连接',
        ),
      ),
      onMenu: (action) {
        if (action == 'edit') showEditDeviceDialog(context, ref, device);
        if (action == 'rename') renameDeviceFlow(context, ref, device);
        if (action == 'remove') removeDeviceFlow(context, ref, device);
      },
    );
  }
}

class _HostGroupCard extends StatelessWidget {
  const _HostGroupCard({required this.children, this.label});

  final String? label;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      decoration: BoxDecoration(color: scheme.surfaceContainerLow, borderRadius: BorderRadius.circular(16)),
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (label != null)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 10, 16, 2),
              child: Text(
                label!,
                style: Theme.of(context).textTheme.labelSmall?.copyWith(color: scheme.onSurfaceVariant),
              ),
            ),
          for (final (index, child) in children.indexed) ...[
            if (index > 0) Divider(height: 1, color: scheme.outlineVariant),
            child,
          ],
        ],
      ),
    );
  }
}

class _HostRow extends StatelessWidget {
  const _HostRow({
    required this.name,
    this.meta,
    this.statusLabel,
    this.statusColor,
    this.busy = false,
    this.action,
    this.onMenu,
  });

  final String name;
  final String? meta;
  final String? statusLabel;
  final Color? statusColor;
  final bool busy;
  final Widget? action;
  final void Function(String action)? onMenu;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
      child: Row(
        children: [
          Icon(Icons.dns_outlined, size: 18, color: scheme.onSurfaceVariant),
          const SizedBox(width: 10),
          Text(name, style: theme.textTheme.bodyMedium?.copyWith(fontWeight: FontWeight.w600)),
          const SizedBox(width: 10),
          if (meta != null)
            Expanded(
              child: Text(
                meta!,
                style: theme.textTheme.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
                overflow: TextOverflow.ellipsis,
              ),
            )
          else
            const Spacer(),
          if (statusLabel != null) ...[
            if (busy)
              const SizedBox(width: 12, height: 12, child: CircularProgressIndicator(strokeWidth: 1.5))
            else
              Icon(Icons.circle, size: 7, color: statusColor),
            const SizedBox(width: 6),
            ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 260),
              child: Text(
                statusLabel!,
                style: theme.textTheme.bodySmall?.copyWith(color: statusColor),
                overflow: TextOverflow.ellipsis,
              ),
            ),
            const SizedBox(width: 8),
          ],
          ?action,
          if (onMenu != null)
            PopupMenuButton<String>(
              tooltip: '设备操作',
              iconSize: 18,
              onSelected: onMenu,
              itemBuilder: (context) => const [
                PopupMenuItem(value: 'edit', child: Text('编辑连接')),
                PopupMenuItem(value: 'rename', child: Text('重命名')),
                PopupMenuItem(value: 'remove', child: Text('移除设备')),
              ],
            ),
        ],
      ),
    );
  }
}
