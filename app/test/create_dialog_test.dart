import 'dart:async';

import 'package:fleet/client/dto.dart';
import 'package:fleet/state/agent_install.dart';
import 'package:fleet/state/agent_models.dart';
import 'package:fleet/state/app_state.dart';
import 'package:fleet/state/dsh_state.dart';
import 'package:fleet/ui/agents/create_dialog.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

const _catalog = [
  CatalogItem(id: 'claude-code', kind: 'claude-code', label: 'Claude Code', available: true, permissionModes: ['default'], defaultModel: 'sonnet'),
];

const _installCatalog = [
  CatalogItem(id: 'claude-code', kind: 'claude-code', label: 'Claude Code', available: true, permissionModes: ['default'], defaultModel: 'sonnet'),
  CatalogItem(id: 'codex', kind: 'codex', label: 'Codex', available: false, installable: true, permissionModes: []),
];

const _workspace = WorkspaceRecord(id: 'w1', path: '/Users/me/proj', name: 'myproj', addedAt: '2026-12-28T00:00:00.000Z');

class _FakeApp extends AppStateNotifier {
  _FakeApp(this._state);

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
            CatalogItem(id: item.id, kind: item.kind, label: item.label, available: true, permissionModes: item.permissionModes)
          else
            item,
      ],
      home: _state.home,
    );
    state = AsyncData(_state);
  }
}

class _FakeInstalls extends AgentInstallsNotifier {
  _FakeInstalls(this._app);

  final _FakeApp _app;
  final calls = <String>[];
  final pending = Completer<void>();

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
  Future<DshState> build() async => const DshState(engine: 'dsh 0.3.0', sessions: [], source: 'test');
}

const _models = ModelsCatalog(
  defaultRef: DshModelRef(provider: 'mm', model: 'default-m'),
  routableProviders: ['mm'],
  groups: [
    ProviderGroup(
      id: 'mm',
      name: 'MiniMax',
      models: [ModelOption(id: 'default-m', name: 'DefaultM'), ModelOption(id: 'chat', name: 'Chat')],
    ),
  ],
);

Widget _host(void Function(CreateConversationRequest?) onResult, {required AppStateNotifier app, AgentInstallsNotifier? installs}) => ProviderScope(
  overrides: [
    appStateProvider.overrideWith(() => app),
    if (installs != null) agentInstallsProvider.overrideWith(() => installs),
    dshSessionsProvider.overrideWith(_FakeDsh.new),
    dshModelsProvider.overrideWith((ref) async => _models),
    agentModelsProvider.overrideWith((ref, agentId) async => const [AgentModel(id: 'sonnet')]),
  ],
  child: MaterialApp(
    home: Scaffold(
      body: Builder(
        builder: (context) => TextButton(
          onPressed: () => showCreateConversationDialog(context, workspaces: const [_workspace], initialWorkspaceId: 'w1').then(onResult),
          child: const Text('open'),
        ),
      ),
    ),
  ),
);

void main() {
  testWidgets('新建对话框可选 DeepSeek 原生并带回选中的引擎模型', (tester) async {
    CreateConversationRequest? request;
    await tester.pumpWidget(_host((value) => request = value, app: _FakeApp(AgentsState(workspaces: const [_workspace], conversations: const [], catalog: _catalog, home: '/'))));
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    expect(find.text('新建对话'), findsOneWidget);
    expect(find.text('Claude Code'), findsOneWidget);

    await tester.tap(find.text('Claude Code'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('DeepSeek 原生（DSH）').last);
    await tester.pumpAndSettle();
    expect(find.text('模型（可选）'), findsOneWidget);
    expect(find.text('权限模式（可选）'), findsNothing);

    await tester.tap(find.text('引擎默认（mm/default-m）'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Chat（MiniMax）').last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('创建'));
    await tester.pumpAndSettle();

    expect(request, isNotNull);
    expect(request!.nativeDsh, isTrue);
    expect(request!.agentId, isNull);
    expect(request!.workspaceId, 'w1');
    expect(request!.dshModel?.provider, 'mm');
    expect(request!.dshModel?.model, 'chat');
  });

  testWidgets('未安装的可装 Agent：选中即触发安装且不改当前选择，装好后自动选上', (tester) async {
    final app = _FakeApp(AgentsState(workspaces: const [_workspace], conversations: const [], catalog: _installCatalog, home: '/'));
    final installs = _FakeInstalls(app);
    await tester.pumpWidget(_host((_) {}, app: app, installs: installs));
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Claude Code'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Codex（未安装，点击安装）').last);
    await tester.pumpAndSettle();
    expect(installs.calls, ['codex']);
    expect(find.text('开始安装「Codex」…'), findsOneWidget);
    expect(find.text('Claude Code'), findsOneWidget);

    installs.pending.complete();
    // 完成提示排在「开始安装」snackbar 之后，先让前者超时退场
    await tester.pump(const Duration(seconds: 5));
    await tester.pumpAndSettle();
    expect(find.text('「Codex」安装完成，可以直接使用了'), findsOneWidget);
    expect(find.text('Codex'), findsOneWidget);
    expect(find.text('模型（可选）'), findsOneWidget);
  });
}
