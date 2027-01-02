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
    this.username,
    this.port,
    this.authMethod,
    this.identityFile,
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
    username: json['username'] as String?,
    port: json['port'] as int?,
    authMethod: json['authMethod'] as String?,
    identityFile: json['identityFile'] as String?,
  );

  final String id;
  final String name;
  final String sshHost;
  final String remoteDir;
  final String addedAt;
  final DeviceStatus status;
  final String? detail;
  final int? localPort;
  final String? username;
  final int? port;
  // agent / identity / password；密码从不下发（DeviceView 无 password 字段）
  final String? authMethod;
  final String? identityFile;

  bool get online => status == DeviceStatus.online;

  /// [user@]host[:port] 展示用连接目标
  String get sshTargetLabel => '${username == null ? '' : '$username@'}$sshHost${port == null ? '' : ':$port'}';
}

/// ~/.ssh/config 只读导入条目（`GET /api/devices/ssh-config`）；added = 已添加为受管设备
class SshConfigEntry {
  const SshConfigEntry({
    required this.alias,
    required this.host,
    required this.added,
    this.username,
    this.port,
    this.identityFile,
  });

  factory SshConfigEntry.fromJson(Map<String, dynamic> json) => SshConfigEntry(
    alias: json['alias'] as String,
    host: json['host'] as String,
    username: json['username'] as String?,
    port: json['port'] as int?,
    identityFile: json['identityFile'] as String?,
    added: json['added'] as bool? ?? false,
  );

  final String alias;
  final String host;
  final String? username;
  final int? port;
  final String? identityFile;
  final bool added;

  String get targetLabel => '${username == null ? '' : '$username@'}$host${port == null ? '' : ':$port'}';
}
