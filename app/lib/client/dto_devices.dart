/// M5 远程设备视图（`GET /api/devices/state`）。记录不含端口与密钥；localPort 仅在线时由本机隧道分配
library;

enum DeviceStatus { offline, connecting, online, error, unknown }

DeviceStatus deviceStatusOf(String? raw) => switch (raw) {
  'offline' => DeviceStatus.offline,
  'connecting' => DeviceStatus.connecting,
  'online' => DeviceStatus.online,
  'error' => DeviceStatus.error,
  _ => DeviceStatus.unknown,
};

class DeviceView {
  const DeviceView({
    required this.id,
    required this.name,
    required this.sshHost,
    required this.remoteDir,
    required this.addedAt,
    required this.status,
    this.detail,
    this.localPort,
  });

  factory DeviceView.fromJson(Map<String, dynamic> json) => DeviceView(
    id: json['id'] as String,
    name: json['name'] as String,
    sshHost: json['sshHost'] as String,
    remoteDir: json['remoteDir'] as String,
    addedAt: json['addedAt'] as String,
    status: deviceStatusOf(json['status'] as String?),
    detail: json['detail'] as String?,
    localPort: json['localPort'] as int?,
  );

  final String id;
  final String name;
  final String sshHost;
  final String remoteDir;
  final String addedAt;
  final DeviceStatus status;
  final String? detail;
  final int? localPort;

  bool get online => status == DeviceStatus.online;
}
