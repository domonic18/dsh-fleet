import 'package:fleet/client/dto.dart';
import 'package:fleet/ui/agents/create/create_dialog.dart';
import 'package:fleet/ui/agents/create/create_dialog_dsh.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'create_dialog_pump_fixture.dart';

void main() {
  testWidgets('新建对话框可选 DSH 并带回选中的引擎模型', (tester) async {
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
    AgentsState state() =>
        AgentsState(workspaces: const [cdWorkspace], conversations: const [], catalog: cdCatalog, home: '/');
    await tester.pumpWidget(cdHost((value) => request = value, app: DialogFakeApp(state()), initialDshAgent: true));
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
    await tester.pumpWidget(
      cdHost((value) => request = value, app: DialogFakeApp(state()), initialDshAgent: true, dsh: DialogBrokenDsh()),
    );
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
      cdHost(
        (_) {},
        app: DialogFakeApp(
          AgentsState(workspaces: const [cdWorkspace], conversations: const [], catalog: cdCatalog, home: '/'),
        ),
        models: const [
          AgentModel(id: 'default'),
          AgentModel(id: 'sonnet'),
        ],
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
    expect(resolveDshModelRef(cdModels, '', ''), isNull);
    expect(
      resolveDshModelRef(cdModels, '', 'high'),
      const DshModelRef(provider: 'mm', model: 'default-m', reasoningEffort: 'high'),
    );
    expect(resolveDshModelRef(cdModels, 'mm/chat', ''), const DshModelRef(provider: 'mm', model: 'chat'));
  });

  testWidgets('高危权限模式确认取消后受控下拉回滚显示默认项', (tester) async {
    final catalog = [
      CatalogItem(
        id: 'claude-code',
        kind: 'claude-code',
        label: 'Claude Code',
        available: true,
        permissionModes: ['default', 'bypassPermissions'],
      ),
      ...cdInstallCatalog.where((item) => item.id != 'claude-code'),
    ];
    await tester.pumpWidget(
      cdHost(
        (_) {},
        app: DialogFakeApp(
          AgentsState(workspaces: const [cdWorkspace], conversations: const [], catalog: catalog, home: '/'),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();

    await tester.tap(find.text('默认').last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('bypassPermissions').last);
    await tester.pumpAndSettle();
    expect(find.text('启用高风险模式'), findsOneWidget);
    await tester.tap(find.widgetWithText(TextButton, '取消').last);
    await tester.pumpAndSettle();
    expect(find.text('启用高风险模式'), findsNothing);
    final values = tester
        .widgetList<DropdownButton<String>>(find.byType(DropdownButton<String>))
        .map((d) => d.value)
        .toList();
    expect(values, containsAll(['claude-code', '']));
    expect(find.text('bypassPermissions'), findsNothing);
  });
}
