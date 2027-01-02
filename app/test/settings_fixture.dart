import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:fleet/client/dto.dart';
import 'package:fleet/client/health_api.dart';
import 'package:fleet/state/agent_install.dart';
import 'package:fleet/state/app_info.dart';
import 'package:fleet/state/app_state.dart';
import 'package:fleet/state/dsh_state.dart';
import 'package:fleet/state/settings_state.dart';

// settings_test / agent_edit_dialog 等用例共用的假目录、假目录快照与安装控制器
const settingsBuiltin = AgentEntry(
  id: 'claude-code',
  kind: 'claude-code',
  label: 'Claude Code',
  command: 'claude',
  args: [],
  preset: false,
  defaultModel: 'sonnet',
  defaultPermissionMode: 'bypassPermissions',
);

const settingsCustom = AgentEntry(
  id: 'mine',
  kind: 'acp',
  label: 'Mine',
  command: 'mine',
  args: ['acp'],
  preset: false,
);

const settingsCodex = AgentEntry(id: 'codex', kind: 'codex', label: 'Codex', command: 'codex', args: [], preset: false);

const settingsCatalog = [
  CatalogItem(
    id: 'claude-code',
    kind: 'claude-code',
    label: 'Claude Code',
    available: true,
    permissionModes: ['default', 'plan', 'bypassPermissions'],
    defaultModel: 'sonnet',
    defaultPermissionMode: 'bypassPermissions',
  ),
  CatalogItem(id: 'mine', kind: 'acp', label: 'Mine', available: false, permissionModes: []),
];

const settingsCodexInstallable = [
  CatalogItem(id: 'codex', kind: 'codex', label: 'Codex', available: false, installable: true, permissionModes: []),
];

class FakeSettingsDirectory extends AgentDirectoryController {
  FakeSettingsDirectory(this.data);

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

class FakeSettingsApp extends AppStateController {
  FakeSettingsApp([this._items = settingsCatalog]);

  List<CatalogItem> _items;

  AgentsState get _state =>
      AgentsState(workspaces: [], conversations: [], catalog: _items, home: '/home', dataDir: '/data');

  @override
  Future<AgentsState> build() async => _state;

  // 镜像真实安装成功后的目录刷新
  void markAvailable(String id) {
    _items = [
      for (final item in _items)
        if (item.id == id)
          CatalogItem(
            id: item.id,
            kind: item.kind,
            label: item.label,
            available: true,
            permissionModes: item.permissionModes,
          )
        else
          item,
    ];
    state = AsyncData(_state);
  }
}

class FakeSettingsInstalls extends AgentInstallsController {
  FakeSettingsInstalls(this._app, {this.initial = const {}});

  final FakeSettingsApp _app;
  final Map<String, AgentInstallProgress> initial;
  final calls = <String>[];
  final pending = Completer<void>();

  @override
  Map<String, AgentInstallProgress> build() => initial;

  @override
  Future<String?> install(String agentId) async {
    calls.add(agentId);
    state = {
      ...state,
      agentId: const AgentInstallProgress(
        running: true,
        stage: 'installing',
        lines: ['npm install @openai/codex@0.180.0'],
      ),
    };
    await pending.future;
    state = {...state}..remove(agentId);
    _app.markAvailable(agentId);
    return null;
  }
}

class FakeSettingsDsh extends DshStateController {
  @override
  Future<DshState> build() async => const DshState(
    engine: 'ready',
    sessions: [],
    source: 'engine',
    engineInfo: EngineInfo(version: '0.3.0-rc.4', path: '/opt/homebrew/bin/dsh', source: 'Homebrew'),
  );
}

Widget settingsHost(Widget page, AgentDirectory data, {AppStateController? app, AgentInstallsController? installs}) =>
    ProviderScope(
      overrides: [
        agentDirectoryProvider.overrideWith(() => FakeSettingsDirectory(data)),
        appStateProvider.overrideWith(() => app ?? FakeSettingsApp()),
        dshStateProvider.overrideWith(FakeSettingsDsh.new),
        appInfoProvider.overrideWith((ref) async => const AppInfo(version: '0.1.0', commit: 'abc1234')),
        if (installs != null) agentInstallsProvider.overrideWith(() => installs),
      ],
      child: MaterialApp(home: Scaffold(body: page)),
    );

AgentDirectory settingsDirectory({List<String> userIds = const []}) =>
    AgentDirectory(agents: [settingsBuiltin, settingsCustom], userIds: userIds, builtinIds: ['claude-code', 'codex']);

Future<void> openAgentMenu(WidgetTester tester, String agentId) async {
  await tester.tap(
    find.descendant(of: find.byKey(ValueKey('agent-row-$agentId')), matching: find.byTooltip('Agent 操作')),
  );
  await tester.pumpAndSettle();
}
