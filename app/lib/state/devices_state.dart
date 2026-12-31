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

  @override
  DevicesState build() {
    _timer?.cancel();
    _timer = Timer.periodic(const Duration(seconds: 5), (_) => refresh());
    ref.onDispose(() => _timer?.cancel());
    Future.microtask(refresh);
    return const DevicesState(devices: [], loaded: false);
  }

  Future<void> refresh() async {
    try {
      final devices = await _fetcher();
      // 轮询结果没变就不换 state：避免每 5 秒一次全壳重建（也让 pumpAndSettle 能停）
      if (state.loaded && state.error == null && _sameDevices(state.devices, devices)) return;
      state = DevicesState(devices: devices, loaded: true);
    } catch (error) {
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
    final device = await addDevice(sshHost: sshHost, name: name, remoteDir: remoteDir, username: username, port: port, authMethod: authMethod, identityFile: identityFile, password: password);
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
    if (x.id != y.id || x.name != y.name || x.status != y.status || x.detail != y.detail || x.localPort != y.localPort || x.remoteDir != y.remoteDir) return false;
  }
  return true;
}

final devicesProvider = NotifierProvider<DevicesController, DevicesState>(DevicesController.new);

/// ~/.ssh/config 只读目录：「同步」与「添加为设备」后由页面 invalidate 重拉
final sshConfigProvider = FutureProvider.autoDispose<List<SshConfigEntry>>((ref) => fetchSshConfig());
