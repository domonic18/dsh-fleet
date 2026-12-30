import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:fleet/client/dto.dart';
import 'package:fleet/client/prefs.dart';
import 'package:fleet/state/agent_install.dart';
import 'package:fleet/state/app_state.dart';
import 'package:fleet/state/dsh_state.dart';
import 'package:fleet/state/settings_state.dart';
import 'package:fleet/state/shell_nav.dart';
import 'package:fleet/ui/agents/capsules.dart';
import 'package:fleet/ui/agents/agent_edit_dialog.dart';
import 'package:fleet/ui/agents/agent_settings_page.dart';
import 'package:fleet/ui/dsh/dsh_settings_page.dart';
import 'package:fleet/ui/settings/agent_config_section.dart';
import 'package:fleet/ui/settings/settings_page.dart';

const _builtin = AgentEntry(
  id: 'claude-code',
  kind: 'claude-code',
  label: 'Claude Code',
  command: 'claude',
  args: [],
  preset: false,
  defaultModel: 'sonnet',
  defaultPermissionMode: 'bypassPermissions',
);

const _custom = AgentEntry(id: 'mine', kind: 'acp', label: 'Mine', command: 'mine', args: ['acp'], preset: false);

const _codex = AgentEntry(id: 'codex', kind: 'codex', label: 'Codex', command: 'codex', args: [], preset: false);

const _catalog = [
  CatalogItem(id: 'claude-code', kind: 'claude-code', label: 'Claude Code', available: true, permissionModes: ['default', 'plan', 'bypassPermissions'], defaultModel: 'sonnet', defaultPermissionMode: 'bypassPermissions'),
  CatalogItem(id: 'mine', kind: 'acp', label: 'Mine', available: false, permissionModes: []),
];

const _codexInstallable = [CatalogItem(id: 'codex', kind: 'codex', label: 'Codex', available: false, installable: true, permissionModes: [])];

class _FakeDirectory extends AgentDirectoryNotifier {
  _FakeDirectory(this.data);

  final AgentDirectory data;
  final removed = <String>[];
  final saved = <Map<String, dynamic>>[];

  @override
  Future<AgentDirectory> build() async => data;

  @override
  Future<void> removeAgent(String id) async {
    removed.add(id);
  }

  @override
  Future<void> saveAgent(Map<String, dynamic> input) async {
    saved.add(input);
  }
}

class _FakeApp extends AppStateNotifier {
  _FakeApp([this._items = _catalog]);

  List<CatalogItem> _items;

  AgentsState get _state => AgentsState(workspaces: [], conversations: [], catalog: _items, home: '/home', dataDir: '/data');

  @override
  Future<AgentsState> build() async => _state;

  // 镜像真实安装成功后的目录刷新
  void markAvailable(String id) {
    _items = [
      for (final item in _items)
        if (item.id == id) CatalogItem(id: item.id, kind: item.kind, label: item.label, available: true, permissionModes: item.permissionModes) else item,
    ];
    state = AsyncData(_state);
  }
}

class _FakeInstalls extends AgentInstallsNotifier {
  _FakeInstalls(this._app, {this.initial = const {}});

  final _FakeApp _app;
  final Map<String, AgentInstallProgress> initial;
  final calls = <String>[];
  final pending = Completer<void>();

  @override
  Map<String, AgentInstallProgress> build() => initial;

  @override
  Future<String?> install(String agentId) async {
    calls.add(agentId);
    state = {...state, agentId: const AgentInstallProgress(running: true, stage: 'installing', lines: ['npm install @openai/codex@0.180.0'])};
    await pending.future;
    state = {...state}..remove(agentId);
    _app.markAvailable(agentId);
    return null;
  }
}

class _FakeDsh extends DshSessionsNotifier {
  @override
  Future<DshState> build() async => const DshState(
    engine: 'ready',
    sessions: [],
    source: 'engine',
    engineInfo: EngineInfo(version: '0.3.0-rc.4', path: '/opt/homebrew/bin/dsh', source: 'Homebrew'),
  );
}

Widget _host(Widget page, AgentDirectory data, {AppStateNotifier? app, AgentInstallsNotifier? installs}) => ProviderScope(
  overrides: [
    agentDirectoryProvider.overrideWith(() => _FakeDirectory(data)),
    appStateProvider.overrideWith(() => app ?? _FakeApp()),
    dshSessionsProvider.overrideWith(_FakeDsh.new),
    if (installs != null) agentInstallsProvider.overrideWith(() => installs),
  ],
  child: MaterialApp(home: Scaffold(body: page)),
);

AgentDirectory _directory({List<String> userIds = const []}) =>
    AgentDirectory(agents: [_builtin, _custom], userIds: userIds, builtinIds: ['claude-code', 'codex']);

Future<void> _openMenu(WidgetTester tester, String agentId) async {
  await tester.tap(find.descendant(of: find.byKey(ValueKey('agent-row-$agentId')), matching: find.byTooltip('Agent 操作')));
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('Agent 配置分区列出目录条目：可用性、启动命令', (tester) async {
    await tester.pumpWidget(_host(const AgentConfigSection(), _directory()));
    await tester.pumpAndSettle();
    expect(find.text('Claude Code'), findsOneWidget);
    expect(find.text('Claude Code · claude'), findsOneWidget);
    expect(find.text('mine · ACP · mine acp'), findsOneWidget);
    // 非用户管理的条目只有「编辑」
    await _openMenu(tester, 'claude-code');
    expect(find.text('编辑'), findsOneWidget);
    expect(find.text('恢复默认'), findsNothing);
    expect(find.text('删除'), findsNothing);
  });
  testWidgets('点 Agent 行推入 Agent 设置页，左上角返回回到列表', (tester) async {
    final app = _FakeApp();
    await tester.pumpWidget(_host(const AgentConfigSection(), _directory(), app: app, installs: _FakeInstalls(app)));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('agent-row-claude-code')));
    await tester.pumpAndSettle();
    expect(find.byType(AgentSettingsPage), findsOneWidget);
    expect(find.text('新对话默认值'), findsOneWidget);
    await tester.tap(find.byTooltip('返回'));
    await tester.pumpAndSettle();
    expect(find.byType(AgentSettingsPage), findsNothing);
    expect(find.text('Agent 目录'), findsOneWidget);
  });

  testWidgets('设置页两栏：左侧分区菜单，默认 Agent 配置，切分区换内容，左上角返回应用', (tester) async {
    await tester.pumpWidget(_host(const SettingsPage(), _directory()));
    await tester.pumpAndSettle();
    expect(find.text('Agent 目录'), findsOneWidget);
    expect(find.text('Claude Code'), findsOneWidget);
    expect(find.text('可用 · 0.3.0-rc.4'), findsNothing);

    await tester.tap(find.text('模型与 API'));
    await tester.pumpAndSettle();
    expect(find.text('外部 Agent 默认模型'), findsOneWidget);
    expect(find.text('Agent 目录'), findsNothing);

    await tester.tap(find.text('关于'));
    await tester.pumpAndSettle();
    // 关于页 DSH 引擎行：中文状态 + 版本，点击推入 DSH 设置页
    expect(find.text('可用 · 0.3.0-rc.4'), findsOneWidget);
    expect(find.text('/data'), findsOneWidget);
    expect(find.text('/home'), findsOneWidget);
    await tester.tap(find.text('DSH 引擎'));
    await tester.pumpAndSettle();
    expect(find.byType(DshSettingsPage), findsOneWidget);
    await tester.tap(find.byTooltip('返回'));
    await tester.pumpAndSettle();
    expect(find.text('DSH 引擎'), findsOneWidget);

    final container = ProviderScope.containerOf(tester.element(find.byType(SettingsPage)));
    container.read(shellPageProvider.notifier).select(shellPageSettings);
    await tester.pumpAndSettle();
    expect(find.text('返回应用'), findsOneWidget);
    await tester.tap(find.text('返回应用'));
    expect(container.read(shellPageProvider), shellPageAgents);
  });

  testWidgets('设置页侧栏可收起：分区菜单隐藏、内容区左上角展开后分区选中态保留', (tester) async {
    writePref('fleet.sidebarCollapsed', '0');
    await tester.pumpWidget(_host(const SettingsPage(), _directory()));
    await tester.pumpAndSettle();
    await tester.tap(find.text('模型与 API'));
    await tester.pumpAndSettle();

    await tester.tap(find.byTooltip('收起侧栏'));
    await tester.pumpAndSettle();
    expect(find.text('返回应用'), findsNothing);
    expect(find.text('外观'), findsNothing);
    expect(find.text('外部 Agent 默认模型'), findsOneWidget);
    expect(find.byTooltip('展开侧栏'), findsOneWidget);

    await tester.tap(find.byTooltip('展开侧栏'));
    await tester.pumpAndSettle();
    expect(find.text('返回应用'), findsOneWidget);
    // 分区菜单行 + 内容区标题各一处
    expect(find.text('模型与 API'), findsNWidgets(2));
    expect(find.text('Agent 目录'), findsNothing);
    writePref('fleet.sidebarCollapsed', '0');
  });

  testWidgets('内置覆盖条目可恢复默认，自定义条目可删除', (tester) async {
    final data = _directory(userIds: ['claude-code', 'mine']);
    await tester.pumpWidget(_host(const AgentConfigSection(), data));
    await tester.pumpAndSettle();
    await _openMenu(tester, 'claude-code');
    await tester.tap(find.text('恢复默认'));
    await tester.pumpAndSettle();
    expect(find.text('恢复默认？'), findsOneWidget);
    await tester.tap(find.text('恢复默认').last);
    await tester.pumpAndSettle();
    await _openMenu(tester, 'mine');
    await tester.tap(find.text('删除'));
    await tester.pumpAndSettle();
    expect(find.text('删除 Agent？'), findsOneWidget);
    await tester.tap(find.text('删除').last);
    await tester.pumpAndSettle();
    final container = ProviderScope.containerOf(tester.element(find.byType(AgentConfigSection)));
    final notifier = container.read(agentDirectoryProvider.notifier) as _FakeDirectory;
    expect(notifier.removed, ['claude-code', 'mine']);
  });

  testWidgets('编辑对话框：新建带类型，已有条目锁 id 与类型', (tester) async {
    Map<String, dynamic>? payload;
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: Builder(
          builder: (context) => TextButton(
            onPressed: () async => payload = await showAgentEditDialog(context),
            child: const Text('open'),
          ),
        ),
      ),
    ));
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('保存'));
    await tester.pump();
    expect(find.text('1-64 位字母、数字、- 或 _'), findsOneWidget);
    expect(find.text('名称不能为空'), findsOneWidget);
    expect(find.text('启动命令不能为空'), findsOneWidget);
    await tester.enterText(find.byType(TextFormField).at(0), 'my-agent');
    await tester.enterText(find.byType(TextFormField).at(1), '我的');
    await tester.enterText(find.byType(TextFormField).at(2), 'node');
    await tester.enterText(find.byType(TextFormField).at(3), '--verbose\nserve');
    await tester.enterText(find.byType(TextFormField).at(4), 'opus\nsonnet');
    await tester.pump();
    await tester.tap(find.text('保存'));
    await tester.pumpAndSettle();
    expect(payload, {'id': 'my-agent', 'label': '我的', 'command': 'node', 'args': ['--verbose', 'serve'], 'kind': 'claude-code', 'models': ['opus', 'sonnet']});

    payload = null;
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    expect(find.text('添加 Agent'), findsOneWidget);
    await tester.tap(find.text('取消'));
    await tester.pumpAndSettle();
    expect(find.text('添加 Agent'), findsNothing);
    expect(payload, isNull);
  });

  testWidgets('编辑已有条目：默认模型回显与锁定字段', (tester) async {
    Map<String, dynamic>? payload;
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: Builder(
          builder: (context) => TextButton(
            onPressed: () async => payload = await showAgentEditDialog(context, existing: _builtin),
            child: const Text('open'),
          ),
        ),
      ),
    ));
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    expect(find.text('编辑 Agent'), findsOneWidget);
    expect(find.text('id'), findsNothing);
    expect(find.text('类型'), findsOneWidget);
    final nameField = tester.widget<TextFormField>(find.byType(TextFormField).at(0));
    expect(nameField.controller?.text, 'Claude Code');
    expect(find.text('sonnet'), findsWidgets);
    await tester.tap(find.text('保存'));
    await tester.pumpAndSettle();
    expect(payload, {
      'id': 'claude-code',
      'label': 'Claude Code',
      'command': 'claude',
      'args': [],
      'defaultModel': 'sonnet',
      'defaultPermissionMode': 'bypassPermissions',
    });
  });

  testWidgets('编辑已有条目：id 与类型不同时仍锁定展示 id 字段', (tester) async {
    Map<String, dynamic>? payload;
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: Builder(
          builder: (context) => TextButton(
            onPressed: () async => payload = await showAgentEditDialog(context, existing: _custom),
            child: const Text('open'),
          ),
        ),
      ),
    ));
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    expect(find.text('id'), findsOneWidget);
    expect(find.text('类型'), findsOneWidget);
    final idField = tester.widget<TextFormField>(find.byType(TextFormField).at(0));
    expect(idField.controller?.text, 'mine');
    expect(idField.enabled, isFalse);
    await tester.tap(find.text('保存'));
    await tester.pumpAndSettle();
    expect(payload, {'id': 'mine', 'label': 'Mine', 'command': 'mine', 'args': ['acp']});
  });

  testWidgets('胶囊显示 Agent 默认值，对话自身配置优先', (tester) async {
    final agent = _catalog[0];
    const plain = ConversationRecord(id: 'c', workspaceId: 'w', agentId: 'claude-code', kind: 'claude-code', title: '', createdAt: '', updatedAt: '', status: 'idle');
    const pinned = ConversationRecord(id: 'c', workspaceId: 'w', agentId: 'claude-code', kind: 'claude-code', title: '', createdAt: '', updatedAt: '', status: 'idle', model: 'opus', permissionMode: 'plan');
    expect(effectiveModel(plain, agent), 'sonnet');
    expect(effectivePermissionMode(plain, agent), 'bypassPermissions');
    expect(effectiveModel(pinned, agent), 'opus');
    expect(effectivePermissionMode(pinned, agent), 'plan');
    // CLI 实际报告模型优先于对话配置，显示短名（去 vendor 前缀与日期后缀）
    const resolved = ConversationRecord(
      id: 'c',
      workspaceId: 'w',
      agentId: 'claude-code',
      kind: 'claude-code',
      title: '',
      createdAt: '',
      updatedAt: '',
      status: 'idle',
      model: 'sonnet',
      resolvedModel: 'anthropic/claude-opus-4-7-20260101',
    );
    expect(effectiveModel(resolved, agent), 'claude-opus-4-7');
    const aliasOnly = ConversationRecord(id: 'c', workspaceId: 'w', agentId: 'claude-code', kind: 'claude-code', title: '', createdAt: '', updatedAt: '', status: 'idle', model: 'default');
    expect(effectiveModel(aliasOnly, agent), 'sonnet');
    const bare = ConversationRecord(id: 'c', workspaceId: 'w', agentId: 'claude-code', kind: 'claude-code', title: '', createdAt: '', updatedAt: '', status: 'idle');
    expect(effectiveModel(bare, null), '默认模型');
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: PermissionCapsule(conversation: plain, agent: agent, running: false, onMode: (_) {}),
      ),
    ));
    expect(find.text('bypassPermissions'), findsOneWidget);
  });

  testWidgets('未安装的可装条目行尾「安装」：点击即装，运行中换成进度 spinner，完成后目录翻为可用', (tester) async {
    final app = _FakeApp(_codexInstallable);
    final installs = _FakeInstalls(app);
    await tester.pumpWidget(_host(const AgentConfigSection(), AgentDirectory(agents: const [_codex], userIds: [], builtinIds: ['codex']), app: app, installs: installs));
    await tester.pumpAndSettle();
    expect(find.text('安装'), findsOneWidget);

    await tester.tap(find.text('安装'));
    // 运行中 spinner 常驻动画，不能 pumpAndSettle
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(installs.calls, ['codex']);
    expect(find.text('开始安装「Codex」…'), findsOneWidget);
    expect(find.text('安装'), findsNothing);
    expect(find.byType(CircularProgressIndicator), findsOneWidget);
    expect(find.byTooltip('npm install @openai/codex@0.180.0'), findsOneWidget);

    installs.pending.complete();
    // 完成提示直接顶掉「开始安装」那条，不必等前者超时
    await tester.pump();
    await tester.pumpAndSettle();
    expect(find.text('「Codex」安装完成，可以直接使用了'), findsOneWidget);
    expect(find.text('开始安装「Codex」…'), findsNothing);
    expect(find.byType(CircularProgressIndicator), findsNothing);
    expect(find.text('安装'), findsNothing);
  });

  testWidgets('安装失败：行尾红色图标可点开日志，关闭即清除', (tester) async {
    final app = _FakeApp(_codexInstallable);
    final installs = _FakeInstalls(
      app,
      initial: const {'codex': AgentInstallProgress(running: false, stage: 'failed', lines: ['npm ERR! code E404', 'npm ERR! 404 Not Found'], error: 'npm 安装失败（E404）')},
    );
    await tester.pumpWidget(_host(const AgentConfigSection(), AgentDirectory(agents: const [_codex], userIds: [], builtinIds: ['codex']), app: app, installs: installs));
    await tester.pumpAndSettle();
    // 失败态不挡「安装」重试入口
    expect(find.text('安装'), findsOneWidget);
    expect(find.byTooltip('安装日志'), findsOneWidget);

    await tester.tap(find.byTooltip('安装日志'));
    await tester.pumpAndSettle();
    expect(find.text('「Codex」安装日志'), findsOneWidget);
    expect(find.textContaining('E404'), findsOneWidget);
    await tester.tap(find.text('关闭'));
    await tester.pumpAndSettle();
    expect(find.byTooltip('安装日志'), findsNothing);
  });
}
