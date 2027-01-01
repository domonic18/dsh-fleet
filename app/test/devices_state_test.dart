import 'dart:async';

import 'package:fleet/client/dto_devices.dart';
import 'package:fleet/state/devices_state.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

const _device = DeviceView(
  id: 'dev1',
  name: 'GPU 盒子',
  sshHost: 'gpu-box',
  remoteDir: '/srv',
  addedAt: '2026-12-01T00:00:00.000Z',
  status: DeviceStatus.online,
);

const _edited = DeviceView(
  id: 'dev1',
  name: 'GPU 盒子',
  sshHost: 'gpu-box',
  remoteDir: '/srv',
  addedAt: '2026-12-01T00:00:00.000Z',
  status: DeviceStatus.online,
  username: 'deploy',
  port: 2222,
  authMethod: 'identity',
  identityFile: '~/.ssh/id_ed25519',
);

void main() {
  test('拉取成功填目录并可 byId 查询', () async {
    final container = ProviderContainer(
      overrides: [
        devicesProvider.overrideWith(() => DevicesController(fetcher: () async => const [_device])),
      ],
    );
    addTearDown(container.dispose);
    container.read(devicesProvider);
    await Future<void>.delayed(Duration.zero);
    final state = container.read(devicesProvider);
    expect(state.loaded, isTrue);
    expect(state.error, isNull);
    expect(state.devices, const [_device]);
    expect(state.byId('dev1')?.name, 'GPU 盒子');
    expect(state.byId('nope'), isNull);
  });

  test('拉取失败保留旧快照并记录错误', () async {
    var fail = false;
    final container = ProviderContainer(
      overrides: [
        devicesProvider.overrideWith(
          () => DevicesController(
            fetcher: () async {
              if (fail) throw Exception('网络错误');
              return const [_device];
            },
          ),
        ),
      ],
    );
    addTearDown(container.dispose);
    container.read(devicesProvider);
    await Future<void>.delayed(Duration.zero);
    expect(container.read(devicesProvider).devices, const [_device]);

    fail = true;
    await container.read(devicesProvider.notifier).refresh();
    final state = container.read(devicesProvider);
    expect(state.devices, const [_device]);
    expect(state.loaded, isTrue);
    expect(state.error, contains('网络错误'));
  });

  test('轮询结果没变不换 state；连接字段（用户名 / 端口 / 认证）变了才换', () async {
    var devices = const [_device];
    final container = ProviderContainer(
      overrides: [devicesProvider.overrideWith(() => DevicesController(fetcher: () async => devices))],
    );
    addTearDown(container.dispose);
    var changes = 0;
    container.listen(devicesProvider, (_, _) => changes += 1);
    container.read(devicesProvider);
    await Future<void>.delayed(Duration.zero);
    expect(changes, 1); // 首次加载

    await container.read(devicesProvider.notifier).refresh();
    expect(changes, 1);

    devices = const [_edited];
    await container.read(devicesProvider.notifier).refresh();
    expect(changes, 2);
    expect(container.read(devicesProvider).devices, const [_edited]);
  });

  test('慢到的旧轮询结果不覆盖已落地的新结果', () async {
    final pending = <Completer<List<DeviceView>>>[];
    final container = ProviderContainer(
      overrides: [
        devicesProvider.overrideWith(
          () => DevicesController(
            fetcher: () {
              final completer = Completer<List<DeviceView>>();
              pending.add(completer);
              return completer.future;
            },
          ),
        ),
      ],
    );
    addTearDown(container.dispose);
    container.read(devicesProvider);
    await Future<void>.delayed(Duration.zero); // 首次拉取（pending[0]）还挂着
    final notifier = container.read(devicesProvider.notifier);
    final slow = notifier.refresh();
    final fast = notifier.refresh();

    pending[2].complete(const [_edited]);
    await fast;
    expect(container.read(devicesProvider).devices, const [_edited]);

    pending[1].complete(const [_device]);
    await slow;
    expect(container.read(devicesProvider).devices, const [_edited]);
  });
}
