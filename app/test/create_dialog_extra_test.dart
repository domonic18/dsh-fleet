import 'package:fleet/client/dto.dart';
import 'package:fleet/state/agent_models.dart';
import 'package:fleet/state/app_state.dart';
import 'package:fleet/state/dsh_state.dart';
import 'package:fleet/ui/agents/create/create_dialog.dart';
import 'package:fleet/ui/common/segmented_pill.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'create_dialog_pump_fixture.dart';

void main() {
  testWidgets('外部 Agent 可选思考深度并带回 effort', (tester) async {
    CreateConversationRequest? request;
    await tester.pumpWidget(
      cdHost(
        (value) => request = value,
        app: DialogFakeApp(
          AgentsState(workspaces: const [cdWorkspace], conversations: const [], catalog: cdEffortCatalog, home: '/'),
        ),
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
    await tester.pumpWidget(
      cdHost(
        (value) => request = value,
        app: DialogFakeApp(
          AgentsState(workspaces: const [cdWorkspace], conversations: const [], catalog: cdCatalog, home: '/'),
        ),
      ),
    );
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
    final app = DialogFakeApp(
      AgentsState(workspaces: const [cdWorkspace], conversations: const [], catalog: cdInstallCatalog, home: '/'),
    );
    final installs = DialogFakeInstalls(app);
    await tester.pumpWidget(cdHost((_) {}, app: app, installs: installs));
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
    const remote = WorkspaceRecord(
      id: 'w2',
      path: '/srv/proj',
      name: 'remote',
      addedAt: '2026-12-28T00:00:00.000Z',
      deviceId: 'dev1',
    );
    final app = DialogFakeApp(
      const AgentsState(
        workspaces: [cdWorkspace, remote],
        conversations: [],
        catalog: [
          CatalogItem(
            id: 'claude-code',
            kind: 'claude-code',
            label: 'Claude Code',
            available: true,
            permissionModes: ['default'],
          ),
          CatalogItem(
            id: 'dev1:codex',
            kind: 'codex',
            label: 'Codex 远端',
            available: true,
            permissionModes: [],
            deviceId: 'dev1',
          ),
          CatalogItem(
            id: 'dev1:claude-code',
            kind: 'claude-code',
            label: 'Claude 远端',
            available: false,
            installable: true,
            permissionModes: [],
            deviceId: 'dev1',
          ),
        ],
        home: '/Users/me',
      ),
    );
    CreateConversationRequest? result;
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          appStateProvider.overrideWith(() => app),
          dshStateProvider.overrideWith(() => DialogFakeDsh()),
          dshModelsProvider.overrideWith((ref) async => cdModels),
          agentModelsProvider.overrideWith((ref, agentId) async => const []),
        ],
        child: MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (context) => TextButton(
                onPressed: () => showCreateConversationDialog(
                  context,
                  workspaces: const [cdWorkspace, remote],
                  initialWorkspaceId: 'w2',
                ).then((value) => result = value),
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
