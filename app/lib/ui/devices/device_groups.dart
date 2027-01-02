import '../../client/dto_devices.dart';
import '../agents/list/bot_overview.dart';

/// 机器人列按设备分组：本机（device == null）在前，远程设备按注册顺序；只有本机时不渲染分组头
class DeviceBotGroup {
  const DeviceBotGroup({required this.device, required this.name, required this.bots});

  final DeviceView? device;
  final String name;
  final List<BotSummary> bots;

  // 分组头没拿到设备状态时不当离线（状态轮询未回来前机器人仍可点）
  bool get online => device == null || device!.status != DeviceStatus.offline && device!.status != DeviceStatus.error;
}

List<DeviceBotGroup> groupBotsByDevice(List<BotSummary> summaries, List<DeviceView> devices) {
  final groups = <DeviceBotGroup>[
    DeviceBotGroup(
      device: null,
      name: '这台电脑',
      bots: [
        for (final summary in summaries)
          if (summary.workspace.deviceId == null) summary,
      ],
    ),
  ];
  final covered = <String>{};
  for (final device in devices) {
    covered.add(device.id);
    groups.add(
      DeviceBotGroup(
        device: device,
        name: device.name,
        bots: [
          for (final summary in summaries)
            if (summary.workspace.deviceId == device.id) summary,
        ],
      ),
    );
  }
  // 状态目录还没加载 / 设备刚被移除时，按机器人自带的设备名兜底分组
  for (final summary in summaries) {
    final deviceId = summary.workspace.deviceId;
    if (deviceId == null || covered.contains(deviceId)) continue;
    covered.add(deviceId);
    groups.add(
      DeviceBotGroup(
        device: null,
        name: summary.workspace.deviceName ?? deviceId,
        bots: [
          for (final other in summaries)
            if (other.workspace.deviceId == deviceId) other,
        ],
      ),
    );
  }
  return groups;
}

bool showDeviceGroupHeaders(List<DeviceBotGroup> groups) =>
    groups.any((group) => group.device != null) || groups.length > 1;
