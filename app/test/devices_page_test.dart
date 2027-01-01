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
      WorkspaceRecord(
        id: 'w2',
        path: '/srv/gamma',
        name: 'gamma',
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
  static final updates = <Map<String, dynamic>>[];

  @override
  Future<DeviceView> update(String id, Map<String, dynamic> fields) async {
    updates.add({'id': id, ...fields});
    return DeviceView.fromJson({
      'id': id,
      ...fields,
      'sshHost': 'gpu-box',
      'remoteDir': '/srv',
      'addedAt': '2026-12-01T00:00:00.000Z',
      'status': 'online',
    });
  }

  @override
  DevicesState build() => const DevicesState(
    devices: [
      DeviceView(
        id: 'dev1',
        name: 'GPU 盒子',
        sshHost: 'gpu-box',
        remoteDir: '/srv',
        addedAt: '2026-12-01T00:00:00.000Z',
        status: DeviceStatus.online,
      ),
      DeviceView(
        id: 'dev2',
        name: '旧机器',
        sshHost: 'old-box',
        remoteDir: '/srv',
        addedAt: '2026-12-02T00:00:00.000Z',
        status: DeviceStatus.error,
        detail: 'SSH 连接失败',
      ),
    ],
    loaded: true,
  );
}

class _FakePasswordDevice extends DevicesController {
  @override
  DevicesState build() => const DevicesState(
    devices: [
      DeviceView(
        id: 'dev9',
        name: 'NAS',
        sshHost: 'nas',
        remoteDir: '~/work',
        addedAt: '2026-12-01T00:00:00.000Z',
        status: DeviceStatus.online,
        username: 'deploy',
        port: 22,
        authMethod: 'password',
      ),
    ],
    loaded: true,
  );

  @override
  Future<DeviceView> update(String id, Map<String, dynamic> fields) =>
      _FakeDevices.updates.isEmpty ? _FakeDevices().update(id, fields) : throw StateError('unexpected');
}

void main() {
  setUp(() => _FakeDevices.updates.clear());

  testWidgets('设备页：本机卡 + 各 SSH 设备卡（状态 / 机器人数 / 错误详情）', (tester) async {
    tester.view.physicalSize = const Size(1200, 1000);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          appStateProvider.overrideWith(() => _FakeApp()),
          devicesProvider.overrideWith(() => _FakeDevices()),
          sshConfigProvider.overrideWith(
            (ref) async => const [
              SshConfigEntry(alias: 'nas', host: 'nas.lan', username: 'deploy', port: 2222, added: true),
              SshConfigEntry(
                alias: 'gpu-box',
                host: 'gpu-box.lan',
                username: 'admin',
                port: 2222,
                identityFile: '~/.ssh/id_ed25519',
                added: false,
              ),
            ],
          ),
        ],
        child: const MaterialApp(home: Scaffold(body: DevicesPage())),
      ),
    );
    await tester.pump();
    expect(find.text('这台电脑'), findsOneWidget);
    expect(find.text('本机 · 1 个机器人'), findsOneWidget);
    expect(find.text('在 fleet 中添加 · 2'), findsOneWidget);
    expect(find.text('GPU 盒子'), findsOneWidget);
    expect(find.text('已连接'), findsOneWidget);
    expect(find.text('断开连接'), findsOneWidget);
    expect(find.text('gpu-box · /srv'), findsOneWidget);
    expect(find.text('旧机器'), findsOneWidget);
    expect(find.text('SSH 连接失败'), findsOneWidget);
    expect(find.text('连接'), findsOneWidget);
    // ~/.ssh/config 只读组：已添加的 nas 不再出现，未添加的 gpu-box 可一键导入
    expect(find.text('来自 ~/.ssh/config · 1（只读）'), findsOneWidget);
    expect(find.text('gpu-box'), findsOneWidget);
    expect(find.text('admin@gpu-box.lan:2222 · ~/.ssh/id_ed25519'), findsOneWidget);
    expect(find.text('添加为设备'), findsOneWidget);
    expect(find.text('nas'), findsNothing);
  });

  testWidgets('添加设备对话框：非法主机或别名本地校验拦截，不发请求', (tester) async {
    tester.view.physicalSize = const Size(1200, 1000);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          appStateProvider.overrideWith(() => _FakeApp()),
          devicesProvider.overrideWith(() => _FakeDevices()),
          sshConfigProvider.overrideWith(
            (ref) async => const [
              SshConfigEntry(alias: 'nas', host: 'nas.lan', username: 'deploy', port: 2222, added: true),
              SshConfigEntry(
                alias: 'gpu-box',
                host: 'gpu-box.lan',
                username: 'admin',
                port: 2222,
                identityFile: '~/.ssh/id_ed25519',
                added: false,
              ),
            ],
          ),
        ],
        child: const MaterialApp(home: Scaffold(body: DevicesPage())),
      ),
    );
    await tester.pump();
    await tester.tap(find.text('添加主机'));
    await tester.pumpAndSettle();
    expect(find.text('添加 SSH 设备'), findsOneWidget);

    await tester.enterText(find.byType(TextField).at(1), 'bad host!');
    await tester.tap(find.text('添加并连接'));
    await tester.pump();
    expect(find.textContaining('主机或别名格式不正确'), findsOneWidget);
  });

  testWidgets('认证方式切换：密钥（身份文件可选）/ 密码，字段按需出现并做必填校验', (tester) async {
    tester.view.physicalSize = const Size(1200, 1000);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          appStateProvider.overrideWith(() => _FakeApp()),
          devicesProvider.overrideWith(() => _FakeDevices()),
          sshConfigProvider.overrideWith(
            (ref) async => const [
              SshConfigEntry(alias: 'nas', host: 'nas.lan', username: 'deploy', port: 2222, added: true),
              SshConfigEntry(
                alias: 'gpu-box',
                host: 'gpu-box.lan',
                username: 'admin',
                port: 2222,
                identityFile: '~/.ssh/id_ed25519',
                added: false,
              ),
            ],
          ),
        ],
        child: const MaterialApp(home: Scaffold(body: DevicesPage())),
      ),
    );
    await tester.pump();
    await tester.tap(find.text('添加主机'));
    await tester.pumpAndSettle();
    expect(find.text('登录密码'), findsNothing);
    expect(find.text('身份文件路径（可选）'), findsOneWidget);
    expect(find.text('留空走 SSH 代理与 ~/.ssh/config 既有配置；密钥须在服务所在机器上可读'), findsOneWidget);

    await tester.tap(find.text('密码'));
    await tester.pumpAndSettle();
    expect(find.text('登录密码'), findsOneWidget);
    expect(find.text('身份文件路径（可选）'), findsNothing);
    await tester.enterText(find.byType(TextField).at(1), 'deploy@builder.example:2222');
    await tester.ensureVisible(find.text('添加并连接'));
    await tester.tap(find.text('添加并连接'));
    await tester.pump();
    expect(find.text('请选择密码登录时填写密码', skipOffstage: false), findsOneWidget);

    await tester.enterText(find.byType(TextField).at(3), '70000');
    await tester.tap(find.text('添加并连接'));
    await tester.pump();
    expect(find.text('SSH 端口须为 1–65535', skipOffstage: false), findsOneWidget);
  });

  testWidgets('编辑连接：预填现有值；从密钥切到密码必须填密码', (tester) async {
    tester.view.physicalSize = const Size(1200, 1000);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          appStateProvider.overrideWith(() => _FakeApp()),
          devicesProvider.overrideWith(() => _FakeDevices()),
        ],
        child: const MaterialApp(home: Scaffold(body: DevicesPage())),
      ),
    );
    await tester.pump();
    await tester.tap(find.byTooltip('设备操作').first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('编辑连接'));
    await tester.pumpAndSettle();
    expect(find.text('编辑连接'), findsOneWidget);
    expect(tester.widget<TextField>(find.byType(TextField).at(0)).controller?.text, 'GPU 盒子');
    expect(tester.widget<TextField>(find.byType(TextField).at(1)).controller?.text, 'gpu-box');
    // 该设备记录里没有端口，预填为空
    expect(tester.widget<TextField>(find.byType(TextField).at(3)).controller?.text, '');

    await tester.tap(find.text('密码'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).at(3), '2222');
    await tester.ensureVisible(find.text('保存'));
    await tester.tap(find.text('保存'));
    await tester.pump();
    expect(find.text('请选择密码登录时填写密码', skipOffstage: false), findsOneWidget);
    expect(_FakeDevices.updates, isEmpty);
  });

  testWidgets('编辑连接：原为密码登录的设备，密码留空保留原密码，保存走 update', (tester) async {
    tester.view.physicalSize = const Size(1200, 1000);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          appStateProvider.overrideWith(() => _FakeApp()),
          devicesProvider.overrideWith(() => _FakePasswordDevice()),
        ],
        child: const MaterialApp(home: Scaffold(body: DevicesPage())),
      ),
    );
    await tester.pump();
    await tester.tap(find.byTooltip('设备操作'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('编辑连接'));
    await tester.pumpAndSettle();
    expect(find.text('登录密码'), findsOneWidget);
    await tester.enterText(find.byType(TextField).at(3), '2222');
    await tester.ensureVisible(find.text('保存'));
    await tester.tap(find.text('保存'));
    await tester.pumpAndSettle();
    expect(_FakeDevices.updates, [
      {
        'id': 'dev9',
        'name': 'NAS',
        'sshHost': 'nas',
        'remoteDir': '~/work',
        'username': 'deploy',
        'port': 2222,
        'authMethod': 'password',
        'identityFile': null,
        'password': '',
      },
    ]);
  });
}
