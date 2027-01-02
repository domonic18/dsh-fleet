import 'package:fleet/client/dto.dart';
import 'package:fleet/client/dto_devices.dart';
import 'package:fleet/client/fs_api.dart';
import 'package:fleet/client/prefs.dart';
import 'package:fleet/state/app_state.dart';
import 'package:fleet/state/devices_state.dart';
import 'package:fleet/state/file_ops.dart';
import 'package:fleet/state/file_tree.dart';
import 'package:fleet/state/session_selection.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

class _FakeApp extends AppStateController {
  @override
  Future<AgentsState> build() async => const AgentsState(
    workspaces: [
      WorkspaceRecord(id: 'w1', path: '/Users/me/alpha', name: 'alpha', addedAt: '2026-12-01T00:00:00.000Z'),
      WorkspaceRecord(
        id: 'w2',
        path: '/Users/me/alpha',
        name: 'alpha-remote',
        addedAt: '2026-12-02T00:00:00.000Z',
        deviceId: 'dev1',
        deviceName: 'GPU 盒子',
      ),
    ],
    conversations: [],
    catalog: [],
    home: '/Users/me',
  );
}

class _FakeDevices extends DevicesController {
  _FakeDevices(this.count);

  final int count;

  @override
  DevicesState build() => DevicesState(
    devices: [
      for (var i = 0; i < count; i++)
        DeviceView(
          id: 'dev$i',
          name: '设备 $i',
          sshHost: 'host$i',
          remoteDir: '/srv',
          addedAt: '2026-12-01T00:00:00.000Z',
          status: DeviceStatus.online,
        ),
    ],
    loaded: true,
  );
}

Future<ProviderContainer> _container(int devices, {List<(String, Map<String, dynamic>)> calls = const []}) async {
  writePref('fleet.selection', '');
  final container = ProviderContainer(
    overrides: [
      appStateProvider.overrideWith(() => _FakeApp()),
      devicesProvider.overrideWith(() => _FakeDevices(devices)),
      fileOpsProvider.overrideWith(
        (ref) => FileOps(
          ref,
          post: (path, body) async {
            calls.add((path, body));
            return const {};
          },
        ),
      ),
    ],
  );
  await container.read(appStateProvider.future);
  return container;
}

void main() {
  test('没有远程设备：不附加归属（与旧行为一致）', () async {
    final container = await _container(0);
    addTearDown(container.dispose);
    container.read(sessionSelectionProvider.notifier).selectWorkspace('w1');
    expect(container.read(fsScopeProvider), noFsScope);
  });

  test('有远程设备：选中本机机器人 → local；选中远端机器人 → deviceId；未选中 → 不声明', () async {
    final container = await _container(1);
    addTearDown(container.dispose);
    final selection = container.read(sessionSelectionProvider.notifier);
    selection.selectWorkspace('w1');
    expect(container.read(fsScopeProvider), (deviceId: null, local: true));
    selection.selectWorkspace('w2');
    expect(container.read(fsScopeProvider), (deviceId: 'dev1', local: false));
  });

  test('fileUrl 按归属带参数', () {
    expect(fileUrl('/a/b.png'), '/api/agents/fs/file?path=%2Fa%2Fb.png');
    expect(
      fileUrl('/a/b.png', scope: (deviceId: 'dev1', local: false)),
      '/api/agents/fs/file?path=%2Fa%2Fb.png&deviceId=dev1',
    );
    expect(
      fileUrl('/a/b.png', scope: (deviceId: null, local: true)),
      '/api/agents/fs/file?path=%2Fa%2Fb.png&localOnly=1',
    );
  });

  test('文件变更动作带归属：撤销删除（restore）也按选中机器人带上', () async {
    final calls = <(String, Map<String, dynamic>)>[];
    final container = await _container(1, calls: calls);
    addTearDown(container.dispose);
    final selection = container.read(sessionSelectionProvider.notifier);
    final ops = container.read(fileOpsProvider);

    selection.selectWorkspace('w2');
    await ops.restore(root: '/srv', ticket: (token: 'tk', path: '/srv/a.txt'));
    expect(calls.single.$1, '/api/agents/fs/restore');
    expect(calls.single.$2, {'token': 'tk', 'deviceId': 'dev1'});

    selection.selectWorkspace('w1');
    await ops.restore(root: '/Users/me/alpha', ticket: (token: 'tk2', path: '/Users/me/alpha/a.txt'));
    expect(calls.last.$1, '/api/agents/fs/restore');
    expect(calls.last.$2, {'token': 'tk2', 'localOnly': true});
  });
}
