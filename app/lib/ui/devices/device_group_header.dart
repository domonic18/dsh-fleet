import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../client/dto_devices.dart';
import 'device_actions.dart';

/// 机器人列设备分组头：状态点 + 设备名（· SSH）+ ⋯菜单；本机组只有名称，无菜单
class DeviceGroupHeader extends ConsumerWidget {
  const DeviceGroupHeader({required this.device, required this.name, this.onAddBot, super.key});

  final DeviceView? device;
  final String name;
  final void Function(String deviceId)? onAddBot;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final status = device?.status;
    final dotColor = switch (status) {
      DeviceStatus.online => scheme.primary,
      DeviceStatus.connecting => scheme.primary,
      DeviceStatus.error => scheme.error,
      null => scheme.primary,
      _ => scheme.onSurfaceVariant,
    };
    return Padding(
      padding: const EdgeInsets.fromLTRB(10, 8, 6, 2),
      child: SizedBox(
        height: 24,
        child: Row(
          children: [
            Container(
              width: 6,
              height: 6,
              decoration: BoxDecoration(color: dotColor, shape: BoxShape.circle),
            ),
            const SizedBox(width: 6),
            Expanded(
              child: Text(
                device == null ? name : '$name · SSH',
                style: theme.textTheme.bodySmall?.copyWith(fontSize: 12, fontWeight: FontWeight.w600),
                overflow: TextOverflow.ellipsis,
              ),
            ),
            if (device != null)
              PopupMenuButton<String>(
                tooltip: '设备操作',
                iconSize: 16,
                padding: EdgeInsets.zero,
                onSelected: (action) {
                  final current = device!;
                  if (action == 'add') onAddBot?.call(current.id);
                  if (action == 'reconnect' && !current.online && current.status != DeviceStatus.connecting) {
                    reconnectDeviceFlow(context, ref, current.id);
                  }
                  if (action == 'rename') renameDeviceFlow(context, ref, current);
                  if (action == 'remove') removeDeviceFlow(context, ref, current);
                },
                itemBuilder: (context) => [
                  PopupMenuItem(
                    value: 'add',
                    enabled: onAddBot != null && device!.online,
                    child: const Text('在此设备添加机器人'),
                  ),
                  PopupMenuItem(
                    value: 'reconnect',
                    enabled: !device!.online && device!.status != DeviceStatus.connecting,
                    child: const Text('重连'),
                  ),
                  const PopupMenuItem(value: 'rename', child: Text('重命名')),
                  const PopupMenuItem(value: 'remove', child: Text('移除设备')),
                ],
              ),
          ],
        ),
      ),
    );
  }
}
