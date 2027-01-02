import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../client/devices_api.dart';
import '../client/dto_devices.dart';

class DevicesState {
  const DevicesState({required this.devices, required this.loaded, this.error});

  final List<DeviceView> devices;
  final bool loaded;
  final String? error;

  DeviceView? byId(String id) {
    for (final device in devices) {
      if (device.id == id) return device;
    }
    return null;
  }
}

/// M5 设备目录与状态：5s 轮询镜像服务端状态机（在线 / 连接中 / 离线 / 错误），动作成功后立即刷新
class DevicesController extends Notifier<DevicesState> {
  DevicesController({Future<List<DeviceView>> Function()? fetcher}) : _fetcher = fetcher ?? fetchDevices;

  final Future<List<DeviceView>> Function() _fetcher;
  Timer? _timer;
  int _requested = 0;
  int _applied = 0;

  @override
  DevicesState build() {
    _timer?.cancel();
    _timer = Timer.periodic(const Duration(seconds: 5), (_) => refresh());
    ref.onDispose(() => _timer?.cancel());
    Future.microtask(refresh);
    return const DevicesState(devices: [], loaded: false);
  }

  Future<void> refresh() async {
    final requested = ++_requested;
    try {
      final devices = await _fetcher();
      // 更新的轮询已落地：慢到的旧结果直接丢弃，不能把状态改回去
      if (requested < _applied) return;
      _applied = requested;
      // 轮询结果没变就不换 state：避免每 5 秒一次全壳重建（也让 pumpAndSettle 能停）
      if (state.loaded && state.error == null && _sameDevices(state.devices, devices)) return;
      state = DevicesState(devices: devices, loaded: true);
    } catch (error) {
      if (requested < _applied) return;
      _applied = requested;
      // 拉取失败保留旧快照（离线设备列表也要能看）
      // 同样的错误重复出现也不换 state（理由同上）
      if (state.error == '$error') return;
      state = DevicesState(devices: state.devices, loaded: state.loaded, error: '$error');
    }
  }

  Future<DeviceView> add({
    required String sshHost,
    String? name,
    String? remoteDir,
    String? username,
    int? port,
    String? authMethod,
    String? identityFile,
    String? password,
  }) async {
    final device = await addDevice(
      sshHost: sshHost,
      name: name,
      remoteDir: remoteDir,
      username: username,
      port: port,
      authMethod: authMethod,
      identityFile: identityFile,
      password: password,
    );
    await refresh();
    return device;
  }

  Future<DeviceView> update(String id, Map<String, dynamic> fields) async {
    final device = await updateDevice(id, fields);
    await refresh();
    return device;
  }

  Future<void> rename(String id, String name) async {
    await renameDevice(id, name);
    await refresh();
  }

  Future<void> disconnect(String id) async {
    await disconnectDevice(id);
    await refresh();
  }

  Future<void> reconnect(String id) async {
    await reconnectDevice(id);
    await refresh();
  }

  Future<void> remove(String id) async {
    await removeDevice(id);
    await refresh();
  }
}

bool _sameDevices(List<DeviceView> a, List<DeviceView> b) {
  if (a.length != b.length) return false;
  for (var i = 0; i < a.length; i++) {
    final (x, y) = (a[i], b[i]);
    if (x.id != y.id ||
        x.name != y.name ||
        x.sshHost != y.sshHost ||
        x.remoteDir != y.remoteDir ||
        x.status != y.status ||
        x.detail != y.detail ||
        x.localPort != y.localPort ||
        x.username != y.username ||
        x.port != y.port ||
        x.authMethod != y.authMethod ||
        x.identityFile != y.identityFile) {
      return false;
    }
  }
  return true;
}

final devicesProvider = NotifierProvider<DevicesController, DevicesState>(DevicesController.new);

/// ~/.ssh/config 只读目录：设备列表一变就重拉（added 标记跟着变），「同步」按钮手动 invalidate
final sshConfigProvider = FutureProvider.autoDispose<List<SshConfigEntry>>((ref) {
  ref.watch(devicesProvider.select((state) => state.devices.map((device) => device.id).join(',')));
  return fetchSshConfig();
});
