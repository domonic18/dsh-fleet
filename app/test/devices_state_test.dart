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

void main() {
  test('拉取成功填目录并可 byId 查询', () async {
    final container = ProviderContainer(
      overrides: [devicesProvider.overrideWith(() => DevicesController(fetcher: () async => const [_device]))],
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
}
