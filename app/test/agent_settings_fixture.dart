import 'dart:async';

import 'package:fleet/client/dto.dart';
import 'package:fleet/state/agent_install.dart';
import 'package:fleet/state/agent_models.dart';
import 'package:fleet/state/app_state.dart';
import 'package:fleet/state/settings_state.dart';
import 'package:fleet/ui/agents/settings/agent_settings_page.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

// agent_settings_page_test 共用的假目录、目录快照、安装控制器与视口工具
const agentSettingsClaude = AgentEntry(
  id: 'claude-code',
  kind: 'claude-code',
  label: 'Claude Code',
  command: 'claude',
  args: ['--print'],
  preset: false,
  defaultModel: 'sonnet',
  defaultPermissionMode: 'plan',
  defaultEffort: 'high',
);

const agentSettingsMine = AgentEntry(
  id: 'mine',
  kind: 'acp',
  label: 'Mine',
  command: 'mine',
  args: ['acp'],
  preset: false,
);

const agentSettingsCodex = AgentEntry(
  id: 'codex',
  kind: 'codex',
  label: 'Codex',
  command: 'codex',
  args: [],
  preset: false,
);

const agentSettingsLonely = AgentEntry(
  id: 'lonely',
  kind: 'claude-code',
  label: 'Lonely',
  command: 'lonely',
  args: [],
  preset: false,
);

const agentSettingsCatalog = [
  CatalogItem(
    id: 'claude-code',
    kind: 'claude-code',
    label: 'Claude Code',
    available: true,
    permissionModes: ['default', 'plan', 'bypassPermissions'],
    efforts: ['low', 'medium', 'high', 'max'],
    version: '2.1.123',
    path: '/opt/homebrew/bin/claude',
    source: 'Homebrew',
  ),
  CatalogItem(id: 'mine', kind: 'acp', label: 'Mine', available: true, permissionModes: []),
];

const agentSettingsCodexInstallable = [
  CatalogItem(
    id: 'codex',
    kind: 'codex',
    label: 'Codex',
    available: false,
    installable: true,
    permissionModes: [],
    efforts: ['minimal', 'low'],
  ),
];

const agentSettingsLonelyMissing = [
  CatalogItem(id: 'lonely', kind: 'claude-code', label: 'Lonely', available: false, permissionModes: []),
];

class FakeAgentSettingsDirectory extends AgentDirectoryController {
  FakeAgentSettingsDirectory(this.data);

  final AgentDirectory data;
  final saved = <Map<String, dynamic>>[];
  final removed = <String>[];

  @override
  Future<AgentDirectory> build() async => data;

  @override
  Future<void> saveAgent(Map<String, dynamic> input) async {
    saved.add(input);
  }

  @override
  Future<void> removeAgent(String id) async {
    removed.add(id);
  }
}

class FakeAgentSettingsApp extends AppStateController {
  FakeAgentSettingsApp([this._items = agentSettingsCatalog, this._conversations = const []]);

  List<CatalogItem> _items;
  final List<ConversationRecord> _conversations;

  AgentsState get _state =>
      AgentsState(workspaces: [], conversations: _conversations, catalog: _items, home: '/home', dataDir: '/data');

  @override
  Future<AgentsState> build() async => _state;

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

class FakeAgentSettingsInstalls extends AgentInstallsController {
  FakeAgentSettingsInstalls(this._app);

  final FakeAgentSettingsApp _app;
  final calls = <String>[];
  final pending = Completer<void>();

  @override
  Map<String, AgentInstallProgress> build() => const {};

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

Widget agentSettingsScope({
  required FakeAgentSettingsDirectory dir,
  FakeAgentSettingsApp? app,
  FakeAgentSettingsInstalls? installs,
  required Widget child,
}) {
  final state = app ?? FakeAgentSettingsApp();
  return ProviderScope(
    // 同一测试里多次 pumpWidget：不带 key 会复用旧容器，override 的假目录不生效
    key: UniqueKey(),
    overrides: [
      agentDirectoryProvider.overrideWith(() => dir),
      appStateProvider.overrideWith(() => state),
      agentInstallsProvider.overrideWith(() => installs ?? FakeAgentSettingsInstalls(state)),
      agentModelsProvider.overrideWith(
        (ref, agentId) async => const [AgentModel(id: 'sonnet'), AgentModel(id: 'opus')],
      ),
    ],
    child: child,
  );
}

AgentDirectory agentSettingsDirectory({List<String> userIds = const []}) => AgentDirectory(
  agents: const [agentSettingsClaude, agentSettingsMine],
  userIds: userIds,
  builtinIds: const ['claude-code', 'codex'],
);

Widget agentSettingsHost(
  String agentId,
  AgentDirectory data, {
  FakeAgentSettingsApp? app,
  FakeAgentSettingsInstalls? installs,
}) => agentSettingsScope(
  dir: FakeAgentSettingsDirectory(data),
  app: app,
  installs: installs,
  child: MaterialApp(home: AgentSettingsPage(agentId: agentId)),
);

// 页面比默认 800×600 视口长：ListView 懒构建，下方卡片要么拉高视口要么滚到可见
void agentSettingsTallViewport(WidgetTester tester) {
  tester.view.physicalSize = const Size(1000, 2000);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);
}
