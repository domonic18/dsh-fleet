import 'api.dart';
import 'dto_devices.dart';

Future<List<DeviceView>> fetchDevices() async {
  final map = await getJson('/api/devices/state');
  return [for (final item in map['devices'] as List) DeviceView.fromJson(item as Map<String, dynamic>)];
}

Future<DeviceView> addDevice({
  required String sshHost,
  String? name,
  String? remoteDir,
  String? username,
  int? port,
  String? authMethod,
  String? identityFile,
  String? password,
}) async {
  final map = await postJson('/api/devices/add', {
    'sshHost': sshHost,
    'name': ?name,
    'remoteDir': ?remoteDir,
    'username': ?username,
    'port': ?port,
    'authMethod': ?authMethod,
    'identityFile': ?identityFile,
    'password': ?password,
  });
  return DeviceView.fromJson(map['device'] as Map<String, dynamic>);
}

Future<DeviceView> renameDevice(String id, String name) async => DeviceView.fromJson(
  (await postJson('/api/devices/rename', {'id': id, 'name': name}))['device'] as Map<String, dynamic>,
);

/// 编辑连接：fields 里的键按服务端语义覆盖（缺省不改、null 清空；密码空串保留原密码）
Future<DeviceView> updateDevice(String id, Map<String, dynamic> fields) async => DeviceView.fromJson(
  (await postJson('/api/devices/update', {'id': id, ...fields}))['device'] as Map<String, dynamic>,
);

Future<void> reconnectDevice(String id) => postJson('/api/devices/reconnect', {'id': id});

Future<void> disconnectDevice(String id) => postJson('/api/devices/disconnect', {'id': id});

Future<List<SshConfigEntry>> fetchSshConfig() async {
  final map = await getJson('/api/devices/ssh-config');
  return [for (final item in map['entries'] as List) SshConfigEntry.fromJson(item as Map<String, dynamic>)];
}

Future<void> removeDevice(String id) => postJson('/api/devices/remove', {'id': id});
