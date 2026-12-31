import 'package:fleet/client/dto_mcp.dart';
import 'package:fleet/state/mcp_state.dart';
import 'package:fleet/ui/settings/mcp_server_form_page.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

const _existingRecord = McpServerRecord(
  name: 'remote',
  own: true,
  entry: McpServerEntry(
    transport: 'streamable-http',
    url: 'https://example.test/mcp',
    headers: {'X-Key': 'v'},
    toolLoading: 'on-demand',
    startupTimeoutMs: 5000,
    toolCallTimeoutMs: 8000,
    reconnect: {'maxAttempts': 3},
    oauth: {'scope': 'read', 'credentialKey': 'mcp-client/remote'},
  ),
);

class _FakeMcpConfig extends McpConfigController {
  _FakeMcpConfig(this.initial);

  final McpState initial;
  final saved = <(String, McpServerEntry)>[];

  @override
  Future<McpState> build() async => initial;

  @override
  Future<void> save(String name, McpServerEntry entry) async {
    saved.add((name, entry));
  }
}

Widget _host(McpConfigController config, {McpServerRecord? server}) => ProviderScope(
  key: UniqueKey(),
  overrides: [mcpConfigProvider.overrideWith(() => config)],
  child: MaterialApp(
    // 真实入口是设置页 MCP 分区（已加载配置）；先 watch 让 provider 就绪，供名称查重读取
    home: Consumer(
      builder: (context, ref, _) {
        ref.watch(mcpConfigProvider);
        return Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () => Navigator.of(context).push(McpServerFormPage.route(server: server)),
              child: const Text('open'),
            ),
          ),
        );
      },
    ),
  ),
);

// ListView 懒构建：表单比默认 800x600 视口高，须先放大视口才能找到底部保存按钮
void _useTallViewport(WidgetTester tester) {
  tester.view.physicalSize = const Size(1000, 2400);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);
}

Future<void> _open(WidgetTester tester) async {
  await tester.tap(find.text('open'));
  await tester.pumpAndSettle();
}

Future<void> _save(WidgetTester tester) async {
  await tester.tap(find.byKey(const ValueKey('mcp-save')));
  await tester.pumpAndSettle();
}

List<TextFormField> _fields(WidgetTester tester) => tester.widgetList<TextFormField>(find.byType(TextFormField)).toList();

void main() {
  test('toPayload 按传输方式只带本组键，oauth/reconnect/超时原样带回', () {
    const stdio = McpServerEntry(
      transport: 'stdio',
      command: 'node',
      args: ['a'],
      env: {'T': '1'},
      cwd: '/tmp',
      url: 'http://ignored',
      headers: {'X': 'y'},
      oauth: {'scope': 'read'},
    );
    expect(stdio.toPayload(), {
      'transport': 'stdio',
      'enabled': true,
      'toolLoading': 'eager',
      'command': 'node',
      'args': ['a'],
      'env': {'T': '1'},
      'cwd': '/tmp',
    });
    expect(_existingRecord.entry.toPayload(), {
      'transport': 'streamable-http',
      'enabled': true,
      'toolLoading': 'on-demand',
      'toolCallTimeoutMs': 8000,
      'startupTimeoutMs': 5000,
      'reconnect': {'maxAttempts': 3},
      'url': 'https://example.test/mcp',
      'headers': {'X-Key': 'v'},
      'oauth': {'scope': 'read', 'credentialKey': 'mcp-client/remote'},
    });
  });

  testWidgets('新建 stdio：校验名称/命令/环境变量，保存后弹出并写入条目', (tester) async {
    _useTallViewport(tester);
    final config = _FakeMcpConfig(const McpState(writable: true, revision: 0, servers: []));
    await tester.pumpWidget(_host(config));
    await _open(tester);

    await _save(tester);
    expect(find.text('1–32 位字母、数字、下划线或连字符'), findsOneWidget);
    expect(find.text('启动命令不能为空'), findsOneWidget);

    await tester.enterText(find.byType(TextFormField).at(0), 'demo');
    await tester.enterText(find.byType(TextFormField).at(1), ' node ');
    await tester.enterText(find.byType(TextFormField).at(2), 'a\n b ');
    await tester.enterText(find.byType(TextFormField).at(3), 'BAD');
    await tester.enterText(find.byType(TextFormField).at(4), ' /tmp ');
    await _save(tester);
    expect(find.text('每行须为 KEY=VALUE'), findsOneWidget);
    expect(config.saved, isEmpty);

    await tester.enterText(find.byType(TextFormField).at(3), ' TOKEN = t ');
    await _save(tester);
    expect(config.saved, hasLength(1));
    final (name, entry) = config.saved.single;
    expect(name, 'demo');
    expect(entry.toPayload(), {
      'transport': 'stdio',
      'enabled': true,
      'toolLoading': 'eager',
      'command': 'node',
      'args': ['a', 'b'],
      'env': {'TOKEN': 't'},
      'cwd': '/tmp',
    });
    expect(find.byType(McpServerFormPage), findsNothing);
  });

  testWidgets('新建重名被拦截；http 校验 URL 且模板 URL 放行，请求头按冒号拆分', (tester) async {
    _useTallViewport(tester);
    final config = _FakeMcpConfig(
      const McpState(writable: true, revision: 0, servers: [_existingRecord]),
    );
    await tester.pumpWidget(_host(config));
    await _open(tester);

    await tester.enterText(find.byType(TextFormField).at(0), 'remote');
    await tester.enterText(find.byType(TextFormField).at(1), 'node');
    await _save(tester);
    expect(find.text('名称已存在'), findsOneWidget);

    await tester.enterText(find.byType(TextFormField).at(0), 'tpl');
    await tester.tap(find.text('Streamable HTTP'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextFormField).at(1), 'ftp://a');
    await _save(tester);
    expect(find.text('URL 须为 http:// 或 https:// 地址'), findsOneWidget);

    await tester.enterText(find.byType(TextFormField).at(1), r'${BASE_URL}/mcp');
    await tester.enterText(find.byType(TextFormField).at(2), 'X-Trace: v:1');
    await _save(tester);
    expect(config.saved, hasLength(1));
    final (name, entry) = config.saved.single;
    expect(name, 'tpl');
    expect(entry.toPayload(), {
      'transport': 'streamable-http',
      'enabled': true,
      'toolLoading': 'eager',
      'url': r'${BASE_URL}/mcp',
      'headers': {'X-Trace': 'v:1'},
    });
  });

  testWidgets('编辑已有 http 服务器：名称锁定，回填并保留 oauth/reconnect/超时', (tester) async {
    _useTallViewport(tester);
    final config = _FakeMcpConfig(const McpState(writable: true, revision: 0, servers: [_existingRecord]));
    await tester.pumpWidget(_host(config, server: _existingRecord));
    await _open(tester);

    expect(find.text('编辑 MCP 服务器'), findsOneWidget);
    final nameField = _fields(tester).first;
    expect(nameField.controller?.text, 'remote');
    expect(nameField.enabled, isFalse);
    expect(find.text('已配置 OAuth 授权，保存时保留原有 OAuth 设置。'), findsOneWidget);
    expect(find.text('https://example.test/mcp'), findsOneWidget);
    expect(find.text('X-Key: v'), findsOneWidget);

    await tester.enterText(find.byType(TextFormField).at(2), 'X-Key: changed');
    await _save(tester);
    expect(config.saved, hasLength(1));
    final (name, entry) = config.saved.single;
    expect(name, 'remote');
    expect(entry.oauth, {'scope': 'read', 'credentialKey': 'mcp-client/remote'});
    expect(entry.reconnect, {'maxAttempts': 3});
    expect(entry.startupTimeoutMs, 5000);
    expect(entry.toolCallTimeoutMs, 8000);
    expect(entry.toolLoading, 'on-demand');
    expect(entry.headers, {'X-Key': 'changed'});
  });
}
