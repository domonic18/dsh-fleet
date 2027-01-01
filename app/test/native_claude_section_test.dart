import 'package:fleet/client/dto.dart';
import 'package:fleet/client/dto_native.dart';
import 'package:fleet/state/app_state.dart';
import 'package:fleet/ui/agents/native_claude_section.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

class _FakeApp extends AppStateController {
  @override
  Future<AgentsState> build() async => const AgentsState(
    workspaces: [],
    conversations: [],
    catalog: [],
    home: '/tmp',
  );

  @override
  Future<void> refresh() async {}
}

void main() {
  const sessionId = '11111111-1111-4111-8111-111111111111';
  final workspace = WorkspaceRecord.fromJson({
    'id': 'a' * 64,
    'path': '/tmp/ws',
    'name': 'ws',
    'addedAt': '2026-12-30T00:00:00.000Z',
  });
  final imported = ConversationRecord.fromJson({
    'id': 'conv-1',
    'workspaceId': workspace.id,
    'agentId': 'claude-code',
    'kind': 'claude-code',
    'title': '导入后的对话',
    'createdAt': '2026-12-20T00:00:00.000Z',
    'updatedAt': '2026-12-20T00:01:00.000Z',
    'status': 'idle',
    'agentSessionRef': sessionId,
  });

  testWidgets('展示未导入原生历史，点击导入后回调对话 id 并移除该项；空列表时不渲染区块', (tester) async {
    var items = [
      const NativeClaudeSession(
        sessionId: sessionId,
        title: '历史对话标题',
        preview: '预览',
        updatedAt: '2026-12-20T00:01:00.000Z',
      ),
    ];
    var importCalls = 0;
    String? openedId;
    await tester.pumpWidget(
      ProviderScope(
        overrides: [appStateProvider.overrideWith(_FakeApp.new)],
        child: MaterialApp(
          home: Scaffold(
            body: SizedBox(
              width: 320,
              child: NativeClaudeSection(
                workspace: workspace,
                fetcher: (_) async => items,
                importer:
                    ({
                      required String workspaceId,
                      required String sessionId,
                    }) async {
                      importCalls += 1;
                      items = [];
                      return imported;
                    },
                onSelectConversation: (id) => openedId = id,
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.pump();
    expect(find.text('Claude Code 历史 · 1'), findsOneWidget);
    expect(find.text('历史对话标题'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('native-claude-$sessionId')));
    await tester.pump();
    await tester.pump();
    expect(importCalls, 1);
    expect(openedId, 'conv-1');
    expect(find.text('历史对话标题'), findsNothing);
    expect(find.text('Claude Code 历史'), findsNothing);
  });
}
