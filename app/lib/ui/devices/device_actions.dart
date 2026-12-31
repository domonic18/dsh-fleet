import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../client/dto_devices.dart';
import '../../state/devices_state.dart';
import '../common/guard.dart';
import '../common/text_field_dialog.dart';

/// 设备操作的共用流程：设备页与机器人列分组头菜单共用
Future<void> reconnectDeviceFlow(BuildContext context, WidgetRef ref, String deviceId) =>
    guardApi(context, () => ref.read(devicesProvider.notifier).reconnect(deviceId));

Future<void> renameDeviceFlow(BuildContext context, WidgetRef ref, DeviceView device) async {
  final name = await showDialog<String>(
    context: context,
    builder: (context) => TextFieldDialog(title: '重命名设备', label: '设备名称', initial: device.name, maxLength: 64),
  );
  if (name == null || name.trim().isEmpty || name.trim() == device.name) return;
  if (!context.mounted) return;
  await guardApi(context, () => ref.read(devicesProvider.notifier).rename(device.id, name.trim()));
}

Future<void> removeDeviceFlow(BuildContext context, WidgetRef ref, DeviceView device) async {
  final confirmed = await showDialog<bool>(
    context: context,
    builder: (context) => AlertDialog(
      title: Text('移除「${device.name}」？'),
      content: const Text('停止连接并删除本机设备记录；远端的 runner 与会话数据保留。'),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('取消')),
        FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('移除设备')),
      ],
    ),
  );
  if (confirmed != true || !context.mounted) return;
  await guardApi(context, () => ref.read(devicesProvider.notifier).remove(device.id));
}
