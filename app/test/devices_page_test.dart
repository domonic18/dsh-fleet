import 'package:fleet/client/dto.dart';
import 'package:fleet/client/dto_devices.dart';
import 'package:fleet/state/app_state.dart';
import 'package:fleet/state/devices_state.dart';
import 'package:fleet/ui/devices/devices_page.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

class _FakeApp extends AppStateController {
  @override
  Future<AgentsState> build() async => const AgentsState(
    workspaces: [
      WorkspaceRecord(id: 'w1', path: '/Users/me/alpha', name: 'alpha', addedAt: '2026-12-01T00:00:00.000Z'),
      WorkspaceRecord(id: 'w2', path: '/srv/gamma', name: 'gamma', addedAt: '2026-12-02T00:00:00.000Z', deviceId: 'dev1', deviceName: 'GPU 盒子'),
    ],
    conversations: [],
    catalog: [],
    home: '/Users/me',
  );
}

class _FakeDevices extends DevicesController {
  @override
  DevicesState build() => const DevicesState(devices: [
    DeviceView(id: 'dev1', name: 'GPU 盒子', sshHost: 'gpu-box', remoteDir: '/srv', addedAt: '2026-12-01T00:00:00.000Z', status: DeviceStatus.online),
    DeviceView(id: 'dev2', name: '旧机器', sshHost: 'old-box', remoteDir: '/srv', addedAt: '2026-12-02T00:00:00.000Z', status: DeviceStatus.error, detail: 'SSH 连接失败'),
  ], loaded: true);
}

void main() {
  testWidgets('设备页：本机卡 + 各 SSH 设备卡（状态 / 机器人数 / 错误详情）', (tester) async {
    tester.view.physicalSize = const Size(1200, 1000);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [appStateProvider.overrideWith(() => _FakeApp()), devicesProvider.overrideWith(() => _FakeDevices())],
        child: const MaterialApp(home: Scaffold(body: DevicesPage())),
      ),
    );
    await tester.pump();
    expect(find.text('这台电脑'), findsOneWidget);
    expect(find.text('本机 · 1 个机器人'), findsOneWidget);
    expect(find.text('GPU 盒子 · SSH'), findsOneWidget);
    expect(find.text('已连接 · 1 个机器人'), findsOneWidget);
    expect(find.text('gpu-box · /srv'), findsOneWidget);
    expect(find.text('旧机器 · SSH'), findsOneWidget);
    expect(find.text('SSH 连接失败'), findsOneWidget);
  });

  testWidgets('添加设备对话框：非法 SSH 别名本地校验拦截，不发请求', (tester) async {
    tester.view.physicalSize = const Size(1200, 1000);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [appStateProvider.overrideWith(() => _FakeApp()), devicesProvider.overrideWith(() => _FakeDevices())],
        child: const MaterialApp(home: Scaffold(body: DevicesPage())),
      ),
    );
    await tester.pump();
    await tester.tap(find.text('添加设备'));
    await tester.pumpAndSettle();
    expect(find.text('添加 SSH 设备'), findsOneWidget);

    await tester.enterText(find.byType(TextField).at(1), 'bad host!');
    await tester.tap(find.text('添加并连接'));
    await tester.pump();
    expect(find.textContaining('SSH 别名须为'), findsOneWidget);
  });
}
