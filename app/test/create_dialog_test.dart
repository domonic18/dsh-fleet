import 'package:fleet/client/dto.dart';
import 'package:fleet/state/agent_models.dart';
import 'package:fleet/state/dsh_state.dart';
import 'package:fleet/ui/agents/create_dialog.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

const _catalog = [
  CatalogItem(id: 'claude-code', kind: 'claude-code', label: 'Claude Code', available: true, permissionModes: ['default'], defaultModel: 'sonnet'),
];

const _workspace = WorkspaceRecord(id: 'w1', path: '/Users/me/proj', name: 'myproj', addedAt: '2026-12-28T00:00:00.000Z');

class _FakeDsh extends DshSessionsNotifier {
  @override
  Future<DshState> build() async => const DshState(engine: 'dsh 0.3.0', sessions: [], source: 'test');
}

void main() {
  testWidgets('新建对话框可选 DeepSeek 原生并带回选中的引擎模型', (tester) async {
    CreateConversationRequest? request;
    await tester.pumpWidget(ProviderScope(
      overrides: [
        dshSessionsProvider.overrideWith(_FakeDsh.new),
        dshModelsProvider.overrideWith(
          (ref) async => const ModelsCatalog(
            defaultRef: DshModelRef(provider: 'mm', model: 'default-m'),
            routableProviders: ['mm'],
            groups: [
              ProviderGroup(
                id: 'mm',
                name: 'MiniMax',
                models: [ModelOption(id: 'default-m', name: 'DefaultM'), ModelOption(id: 'chat', name: 'Chat')],
              ),
            ],
          ),
        ),
        agentModelsProvider.overrideWith((ref, agentId) async => const [AgentModel(id: 'sonnet')]),
      ],
      child: MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () async => request = await showCreateConversationDialog(
                context,
                workspaces: const [_workspace],
                catalog: _catalog,
                initialWorkspaceId: 'w1',
              ),
              child: const Text('open'),
            ),
          ),
        ),
      ),
    ));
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
}
