import 'dart:async';

import 'package:fleet/client/dto.dart';
import 'package:fleet/state/agent_install.dart';
import 'package:fleet/state/agent_models.dart';
import 'package:fleet/state/app_state.dart';
import 'package:fleet/state/dsh_state.dart';
import 'package:fleet/ui/agents/create_dialog.dart';
import 'package:fleet/ui/agents/create_dialog_dsh.dart';
import 'package:fleet/ui/common/segmented_pill.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

const _catalog = [
  CatalogItem(id: 'claude-code', kind: 'claude-code', label: 'Claude Code', available: true, permissionModes: ['default'], defaultModel: 'sonnet'),
];

const _effortCatalog = [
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

const _installCatalog = [
  CatalogItem(id: 'claude-code', kind: 'claude-code', label: 'Claude Code', available: true, permissionModes: ['default'], defaultModel: 'sonnet'),
  CatalogItem(id: 'codex', kind: 'codex', label: 'Codex', available: false, installable: true, permissionModes: []),
];

const _workspace = WorkspaceRecord(id: 'w1', path: '/Users/me/proj', name: 'myproj', addedAt: '2026-12-28T00:00:00.000Z');

class _FakeApp extends AppStateController {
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

class _FakeInstalls extends AgentInstallsController {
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

class _FakeDsh extends DshStateController {
  @override
  Future<DshState> build() async => const DshState(engine: 'dsh 0.3.0', sessions: [], source: 'test');
}

class _BrokenDsh extends DshStateController {
  @override
  Future<DshState> build() async => throw Exception('引擎不可用');
}

const _models = ModelsCatalog(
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
          efforts: [DshEffort(id: 'low', name: 'Low'), DshEffort(id: 'high', name: 'High')],
          defaultEffort: 'low',
        ),
        ModelOption(id: 'chat', name: 'Chat'),
      ],
    ),
  ],
);

Widget _host(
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
    dshStateProvider.overrideWith(() => dsh ?? _FakeDsh()),
    dshModelsProvider.overrideWith((ref) async => _models),
    agentModelsProvider.overrideWith((ref, agentId) async => models),
  ],
  child: MaterialApp(
    home: Scaffold(
      body: Builder(
        builder: (context) => TextButton(
          onPressed: () => showCreateConversationDialog(
            context,
            workspaces: const [_workspace],
            initialWorkspaceId: 'w1',
            initialDshAgent: initialDshAgent,
          ).then(onResult),
          child: const Text('open'),
        ),
      ),
    ),
  ),
);

void main() {
  testWidgets('新建对话框可选 DSH 并带回选中的引擎模型', (tester) async {
    CreateConversationRequest? request;
    await tester.pumpWidget(_host((value) => request = value, app: _FakeApp(AgentsState(workspaces: const [_workspace], conversations: const [], catalog: _catalog, home: '/'))));
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    expect(find.text('新建对话'), findsOneWidget);
    expect(find.text('Claude Code'), findsOneWidget);

    await tester.tap(find.text('Claude Code'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('DSH').last);
    await tester.pumpAndSettle();
    expect(find.text('模型（可选）'), findsOneWidget);
    expect(find.text('权限模式（可选）'), findsNothing);
    expect(find.text('思考深度（可选）'), findsOneWidget);
    expect(find.text('Low'), findsOneWidget);

    await tester.tap(find.text('引擎默认（mm/default-m）'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Chat（MiniMax）').last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('创建'));
    await tester.pumpAndSettle();

    expect(request, isNotNull);
    expect(request!.target, isA<DshTarget>());
    expect(request!.workspaceId, 'w1');
    expect(request!.dshModel?.provider, 'mm');
    expect(request!.dshModel?.model, 'chat');
  });

  testWidgets('initialDshAgent 预选 DSH；引擎不可用时回落首个可用 Agent', (tester) async {
    CreateConversationRequest? request;
    AgentsState state() => AgentsState(workspaces: const [_workspace], conversations: const [], catalog: _catalog, home: '/');
    await tester.pumpWidget(_host((value) => request = value, app: _FakeApp(state()), initialDshAgent: true));
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    expect(find.text('DSH'), findsOneWidget);
    expect(find.text('模型（可选）'), findsOneWidget);
    expect(find.text('权限模式（可选）'), findsNothing);
    await tester.tap(find.text('创建'));
    await tester.pumpAndSettle();
    expect(request?.target, isA<DshTarget>());
    expect(request?.dshModel, isNull);

    // 状态接口失败 = 引擎不可用：DSH 项禁用，回落首个可用 Agent 而非停在禁用项上
    //（换了容器就得换 notifier 实例：同一个实例不能挂到两个 ProviderScope 上）
    await tester.pumpWidget(_host((value) => request = value, app: _FakeApp(state()), initialDshAgent: true, dsh: _BrokenDsh()));
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    expect(find.text('Claude Code'), findsOneWidget);
    expect(find.text('DSH（引擎不可用）'), findsNothing);
    await tester.tap(find.text('创建'));
    await tester.pumpAndSettle();
    expect(request?.target, const AgentTarget('claude-code'));
  });

  testWidgets('模型下拉不重复列出 default 别名', (tester) async {
    await tester.pumpWidget(
      _host(
        (_) {},
        app: _FakeApp(AgentsState(workspaces: const [_workspace], conversations: const [], catalog: _catalog, home: '/')),
        models: const [AgentModel(id: 'default'), AgentModel(id: 'sonnet')],
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('默认（sonnet）'));
    await tester.pumpAndSettle();
    expect(find.text('sonnet'), findsOneWidget);
    expect(find.text('default'), findsNothing);
    expect(find.text('自定义…'), findsOneWidget);
  });

  test('resolveDshModelRef：默认模型无 effort 返回 null，选档位或换模型才生成引用', () {
    expect(resolveDshModelRef(_models, '', ''), isNull);
    expect(resolveDshModelRef(_models, '', 'high'), const DshModelRef(provider: 'mm', model: 'default-m', reasoningEffort: 'high'));
    expect(resolveDshModelRef(_models, 'mm/chat', ''), const DshModelRef(provider: 'mm', model: 'chat'));
  });

  testWidgets('外部 Agent 可选思考深度并带回 effort', (tester) async {
    CreateConversationRequest? request;
    await tester.pumpWidget(
      _host(
        (value) => request = value,
        app: _FakeApp(AgentsState(workspaces: const [_workspace], conversations: const [], catalog: _effortCatalog, home: '/')),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    expect(find.text('思考深度（可选）'), findsOneWidget);
    expect(find.descendant(of: find.byType(SegmentedPill<String>), matching: find.text('默认')), findsOneWidget);
    await tester.tap(find.text('高'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('创建'));
    await tester.pumpAndSettle();
    expect(request, isNotNull);
    expect(request!.target, const AgentTarget('claude-code'));
    expect(request!.effort, 'high');
    expect(request!.model, isNull);
  });

  testWidgets('DSH 默认模型可选思考深度，随模型引用下发 reasoningEffort', (tester) async {
    CreateConversationRequest? request;
    await tester.pumpWidget(_host((value) => request = value, app: _FakeApp(AgentsState(workspaces: const [_workspace], conversations: const [], catalog: _catalog, home: '/'))));
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Claude Code'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('DSH').last);
    await tester.pumpAndSettle();
    expect(find.text('Low'), findsOneWidget);
    await tester.tap(find.text('High'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('创建'));
    await tester.pumpAndSettle();
    expect(request?.dshModel?.provider, 'mm');
    expect(request?.dshModel?.model, 'default-m');
    expect(request?.dshModel?.reasoningEffort, 'high');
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

  testWidgets('远程机器人：只列该主机的 Agent、无 DSH、不可用项不能一键安装；换机器人后 Agent 跟着换', (tester) async {
    const remote = WorkspaceRecord(id: 'w2', path: '/srv/proj', name: 'remote', addedAt: '2026-12-28T00:00:00.000Z', deviceId: 'dev1');
    final app = _FakeApp(
      const AgentsState(
        workspaces: [_workspace, remote],
        conversations: [],
        catalog: [
          CatalogItem(id: 'claude-code', kind: 'claude-code', label: 'Claude Code', available: true, permissionModes: ['default']),
          CatalogItem(id: 'dev1:codex', kind: 'codex', label: 'Codex 远端', available: true, permissionModes: [], deviceId: 'dev1'),
          CatalogItem(id: 'dev1:claude-code', kind: 'claude-code', label: 'Claude 远端', available: false, installable: true, permissionModes: [], deviceId: 'dev1'),
        ],
        home: '/Users/me',
      ),
    );
    CreateConversationRequest? result;
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          appStateProvider.overrideWith(() => app),
          dshStateProvider.overrideWith(() => _FakeDsh()),
          dshModelsProvider.overrideWith((ref) async => _models),
          agentModelsProvider.overrideWith((ref, agentId) async => const []),
        ],
        child: MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (context) => TextButton(
                onPressed: () => showCreateConversationDialog(context, workspaces: const [_workspace, remote], initialWorkspaceId: 'w2').then((value) => result = value),
                child: const Text('open'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    // 远端机器人：默认选中该主机的 Agent，下拉里没有本机 Agent 与 DSH
    expect(find.text('Codex 远端'), findsOneWidget);
    await tester.tap(find.text('Codex 远端'));
    await tester.pumpAndSettle();
    expect(find.text('Claude Code'), findsNothing);
    expect(find.text('DSH'), findsNothing);
    expect(find.text('Claude 远端（未检测到 CLI）'), findsOneWidget);

    // 关掉 Agent 下拉（点菜单外）再换到本机机器人：Agent 回落本机首个可用
    await tester.tapAt(const Offset(5, 5));
    await tester.pumpAndSettle();
    await tester.tap(find.text('remote'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('myproj').last);
    await tester.pumpAndSettle();
    expect(find.text('Claude Code'), findsWidgets);

    await tester.tap(find.text('创建'));
    await tester.pumpAndSettle();
    expect(result?.workspaceId, 'w1');
    expect(result?.target, const AgentTarget('claude-code'));
  });
}
