import 'dart:async';

import 'package:fleet/client/dto.dart';
import 'package:fleet/state/agent_install.dart';
import 'package:fleet/state/agent_models.dart';
import 'package:fleet/state/app_state.dart';
import 'package:fleet/state/dsh_state.dart';
import 'package:fleet/ui/agents/create/create_dialog.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

const cdCatalog = [
  CatalogItem(
    id: 'claude-code',
    kind: 'claude-code',
    label: 'Claude Code',
    available: true,
    permissionModes: ['default'],
    defaultModel: 'sonnet',
  ),
];

const cdEffortCatalog = [
  CatalogItem(
    id: 'claude-code',
    kind: 'claude-code',
    label: 'Claude Code',
    available: true,
    permissionModes: ['default'],
    efforts: ['low', 'medium', 'high', 'xhigh', 'max'],
    defaultEffort: 'medium',
  ),
];

const cdInstallCatalog = [
  CatalogItem(
    id: 'claude-code',
    kind: 'claude-code',
    label: 'Claude Code',
    available: true,
    permissionModes: ['default'],
    defaultModel: 'sonnet',
  ),
  CatalogItem(id: 'codex', kind: 'codex', label: 'Codex', available: false, installable: true, permissionModes: []),
];

const cdWorkspace = WorkspaceRecord(
  id: 'w1',
  path: '/Users/me/proj',
  name: 'myproj',
  addedAt: '2026-12-28T00:00:00.000Z',
);

class DialogFakeApp extends AppStateController {
  DialogFakeApp(this._state);

  AgentsState _state;

  @override
  Future<AgentsState> build() async => _state;

  // 镜像真实安装成功后的目录刷新
  void markAvailable(String id) {
    _state = AgentsState(
      workspaces: _state.workspaces,
      conversations: _state.conversations,
      catalog: [
        for (final item in _state.catalog)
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
      ],
      home: _state.home,
    );
    state = AsyncData(_state);
  }
}

class DialogFakeInstalls extends AgentInstallsController {
  DialogFakeInstalls(this._app);

  final DialogFakeApp _app;
  final calls = <String>[];
  final pending = Completer<void>();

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

class DialogFakeDsh extends DshStateController {
  @override
  Future<DshState> build() async => const DshState(engine: 'dsh 0.3.0', sessions: [], source: 'test');
}

class DialogBrokenDsh extends DshStateController {
  @override
  Future<DshState> build() async => throw Exception('引擎不可用');
}

const cdModels = ModelsCatalog(
  defaultRef: DshModelRef(provider: 'mm', model: 'default-m'),
  routableProviders: ['mm'],
  groups: [
    ProviderGroup(
      id: 'mm',
      name: 'MiniMax',
      models: [
        ModelOption(
          id: 'default-m',
          name: 'DefaultM',
          efforts: [
            DshEffort(id: 'low', name: 'Low'),
            DshEffort(id: 'high', name: 'High'),
          ],
          defaultEffort: 'low',
        ),
        ModelOption(id: 'chat', name: 'Chat'),
      ],
    ),
  ],
);

Widget cdHost(
  void Function(CreateConversationRequest?) onResult, {
  required AppStateController app,
  AgentInstallsController? installs,
  List<AgentModel> models = const [AgentModel(id: 'sonnet')],
  bool initialDshAgent = false,
  DshStateController? dsh,
}) => ProviderScope(
  // 同一测试里多次 pumpWidget：不带 key 会复用旧容器，换不掉 dshStateProvider 的假实现
  key: UniqueKey(),
  overrides: [
    appStateProvider.overrideWith(() => app),
    if (installs != null) agentInstallsProvider.overrideWith(() => installs),
    dshStateProvider.overrideWith(() => dsh ?? DialogFakeDsh()),
    dshModelsProvider.overrideWith((ref) async => cdModels),
    agentModelsProvider.overrideWith((ref, agentId) async => models),
  ],
  child: MaterialApp(
    home: Scaffold(
      body: Builder(
        builder: (context) => TextButton(
          onPressed: () => showCreateConversationDialog(
            context,
            workspaces: const [cdWorkspace],
            initialWorkspaceId: 'w1',
            initialDshAgent: initialDshAgent,
          ).then(onResult),
          child: const Text('open'),
        ),
      ),
    ),
  ),
);
