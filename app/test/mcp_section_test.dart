import 'package:fleet/client/dto_mcp.dart';
import 'package:fleet/state/mcp_state.dart';
import 'package:fleet/ui/settings/mcp_labels.dart';
import 'package:fleet/ui/settings/mcp_section.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

const _stdioEntry = McpServerEntry(transport: 'stdio', command: 'node', args: ['/tmp/s.mjs']);
const _httpEntry = McpServerEntry(transport: 'streamable-http', url: 'https://example.test/mcp', enabled: false);

class _FakeMcpConfig extends McpConfigController {
  _FakeMcpConfig(this.initial);

  final McpState initial;
  final toggled = <(String, bool)>[];
  final removed = <String>[];
  final restarted = <String>[];
  McpProbeResult probeResult = const McpProbeResult(
    ok: true,
    serverName: 'fake-mcp',
    serverVersion: '1.0.0',
    toolNames: ['echo', 'ping'],
    durationMs: 12,
  );

  @override
  Future<McpState> build() async => initial;

  @override
  Future<void> setEnabled(String name, bool enabled) async {
    toggled.add((name, enabled));
  }

  @override
  Future<void> remove(String name) async {
    removed.add(name);
    final current = state.value!;
    state = AsyncData(
      McpState(
        writable: current.writable,
        revision: current.revision + 1,
        servers: [
          for (final server in current.servers)
            if (server.name != name) server,
        ],
      ),
    );
  }

  @override
  Future<McpProbeResult> probe(String name) async => probeResult;

  @override
  Future<void> restart(String name) async {
    restarted.add(name);
  }
}

class _FakeRunning extends McpRunningController {
  _FakeRunning(this.initial);

  final List<McpRunningServer> initial;

  @override
  List<McpRunningServer> build() => initial;
}

Widget _host(McpConfigController config, {List<McpRunningServer> running = const []}) => ProviderScope(
  key: UniqueKey(),
  overrides: [
    mcpConfigProvider.overrideWith(() => config),
    mcpRunningProvider.overrideWith(() => _FakeRunning(running)),
  ],
  child: const MaterialApp(home: Scaffold(body: McpSection())),
);

Future<void> _openMenu(WidgetTester tester, String name) async {
  await tester.tap(find.descendant(of: find.byKey(ValueKey('mcp-row-$name')), matching: find.byTooltip('服务器操作')));
  await tester.pumpAndSettle();
}

void main() {
  test('状态文案：各宿主状态与「已移除」标注', () {
    expect(mcpServerStatus(null), '未连接');
    expect(
      mcpServerStatus(const McpRunningServer(name: 'a', configured: true, state: 'connected', toolCount: 3)),
      '已连接 · 3 个工具',
    );
    expect(mcpServerStatus(const McpRunningServer(name: 'a', configured: true, state: 'connecting')), '连接中');
    expect(mcpServerStatus(const McpRunningServer(name: 'a', configured: true, state: 'reconnecting')), '连接中');
    expect(
      mcpServerStatus(const McpRunningServer(name: 'a', configured: true, state: 'waiting-authorization')),
      '等待授权',
    );
    expect(mcpServerStatus(const McpRunningServer(name: 'a', configured: true, state: 'waiting-credentials')), '等待凭据');
    expect(mcpServerStatus(const McpRunningServer(name: 'a', configured: true, state: 'failed')), '失败');
    expect(mcpServerStatus(const McpRunningServer(name: 'a', configured: true, state: 'disabled')), '已停');
    expect(mcpServerStatus(const McpRunningServer(name: 'a', configured: true, state: 'closed')), '已停');
    expect(mcpServerStatus(const McpRunningServer(name: 'a', configured: false, state: 'closed')), '已停 · 已移除');
  });

  testWidgets('无服务器时显示空提示', (tester) async {
    await tester.pumpWidget(_host(_FakeMcpConfig(const McpState(writable: true, revision: 0, servers: []))));
    await tester.pumpAndSettle();
    expect(find.text('还没有 MCP 服务器'), findsOneWidget);
  });

  testWidgets('列表显示配置与实时状态；残留未配置条目无开关与删除', (tester) async {
    final config = _FakeMcpConfig(
      const McpState(
        writable: true,
        revision: 2,
        servers: [
          McpServerRecord(name: 'demo', entry: _stdioEntry, own: true),
          McpServerRecord(name: 'remote', entry: _httpEntry, own: false),
        ],
      ),
    );
    await tester.pumpWidget(
      _host(
        config,
        running: const [
          McpRunningServer(name: 'demo', configured: true, state: 'connected', toolCount: 2),
          McpRunningServer(name: 'remote', configured: true, state: 'failed', lastError: 'boom'),
          McpRunningServer(name: 'stale', configured: false, state: 'closed'),
        ],
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('已连接 · 2 个工具 · node'), findsOneWidget);
    expect(find.text('失败 · https://example.test/mcp'), findsOneWidget);
    expect(find.text('boom'), findsOneWidget);
    expect(find.text('已停 · 已移除'), findsOneWidget);
    // demo 与 remote 各一个 Switch，stale 没有
    expect(find.byType(Switch), findsNWidgets(2));
    final remoteSwitch = tester.widget<Switch>(
      find.descendant(of: find.byKey(const ValueKey('mcp-row-remote')), matching: find.byType(Switch)),
    );
    expect(remoteSwitch.value, isFalse);
  });

  testWidgets('开关调用 setEnabled；菜单含测试连接/重启，删除需确认', (tester) async {
    final config = _FakeMcpConfig(
      const McpState(
        writable: true,
        revision: 1,
        servers: [McpServerRecord(name: 'demo', entry: _stdioEntry, own: true)],
      ),
    );
    await tester.pumpWidget(
      _host(
        config,
        running: const [McpRunningServer(name: 'demo', configured: true, state: 'connected', toolCount: 2)],
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.byType(Switch));
    await tester.pumpAndSettle();
    expect(config.toggled, [('demo', false)]);

    await _openMenu(tester, 'demo');
    await tester.tap(find.text('重启'));
    await tester.pumpAndSettle();
    expect(config.restarted, ['demo']);
    expect(find.text('已请求重启「demo」'), findsOneWidget);

    await _openMenu(tester, 'demo');
    await tester.tap(find.text('测试连接'));
    await tester.pumpAndSettle();
    expect(find.text('连接测试 · demo'), findsOneWidget);
    expect(find.text('连接成功'), findsOneWidget);
    expect(find.text('12 ms'), findsOneWidget);
    expect(find.text('echo'), findsOneWidget);
    await tester.tap(find.text('关闭'));
    await tester.pumpAndSettle();

    await _openMenu(tester, 'demo');
    await tester.tap(find.text('删除'));
    await tester.pumpAndSettle();
    expect(find.text('删除 MCP 服务器？'), findsOneWidget);
    await tester.tap(find.text('删除').last);
    await tester.pumpAndSettle();
    expect(config.removed, ['demo']);
    // 配置已删，但宿主实时状态仍残留该服务器 → 行仍在但只读（无开关、无删除）
    expect(find.byType(Switch), findsNothing);
  });

  testWidgets('测试连接失败：弹窗展示阶段与原因', (tester) async {
    final config = _FakeMcpConfig(
      const McpState(
        writable: true,
        revision: 1,
        servers: [McpServerRecord(name: 'demo', entry: _stdioEntry, own: true)],
      ),
    )..probeResult = const McpProbeResult(ok: false, stage: 'connect', message: 'spawn ENOENT', durationMs: 5);
    await tester.pumpWidget(_host(config));
    await tester.pumpAndSettle();
    await _openMenu(tester, 'demo');
    await tester.tap(find.text('测试连接'));
    await tester.pumpAndSettle();
    expect(find.text('连接失败'), findsOneWidget);
    expect(find.text('连接'), findsOneWidget);
    expect(find.text('spawn ENOENT'), findsOneWidget);
  });
}
