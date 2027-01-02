import 'package:fleet/client/dto.dart';
import 'package:fleet/state/create_session_core.dart';
import 'package:fleet/state/new_session_request.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const modelRef = DshModelRef(provider: 'deepseek', model: 'deepseek-chat');

  test('DSH 目标创建会话并在给定 dshModel 时选定模型', () async {
    final calls = <String>[];
    final created = await createSessionCore(
      request: const CreateConversationRequest(workspaceId: 'ws-1', target: DshTarget(), dshModel: modelRef),
      workspacePath: '/tmp/ws',
      createDshSession: ({cwd}) async {
        calls.add('create:$cwd');
        return const SessionSummary(sessionId: 's-1');
      },
      selectDshModel: (id, m) async => calls.add('model:$id:${m.model}'),
      createAgentConversation: ({required workspaceId, required agentId, model, permissionMode, effort}) async =>
          throw StateError('不应调用'),
    );
    expect(calls, ['create:/tmp/ws', 'model:s-1:deepseek-chat']);
    expect(created.isDsh, isTrue);
    expect(created.id, 's-1');
    expect(created.workspaceId, 'ws-1');
  });

  test('DSH 未指定 dshModel 时跳过 selectModel', () async {
    var selected = 0;
    final created = await createSessionCore(
      request: const CreateConversationRequest(workspaceId: 'ws-1', target: DshTarget()),
      workspacePath: null,
      createDshSession: ({cwd}) async => const SessionSummary(sessionId: 's-2'),
      selectDshModel: (id, m) async => selected++,
      createAgentConversation: ({required workspaceId, required agentId, model, permissionMode, effort}) async =>
          throw StateError('不应调用'),
    );
    expect(selected, 0);
    expect(created.id, 's-2');
  });

  test('外部 Agent 透传模型/权限/effort 并以返回记录的 workspaceId 与 id 为准', () async {
    final created = await createSessionCore(
      request: const CreateConversationRequest(
        workspaceId: 'ws-1',
        target: AgentTarget('claude-code'),
        model: 'sonnet',
        permissionMode: 'default',
        effort: 'high',
      ),
      workspacePath: '/tmp/ws',
      createDshSession: ({cwd}) async => throw StateError('不应调用'),
      selectDshModel: (id, m) async => throw StateError('不应调用'),
      createAgentConversation: ({required workspaceId, required agentId, model, permissionMode, effort}) async {
        expect(agentId, 'claude-code');
        expect(model, 'sonnet');
        expect(permissionMode, 'default');
        expect(effort, 'high');
        return ConversationRecord.fromJson({
          'id': 'conv-9',
          'workspaceId': 'ws-canonical',
          'agentId': agentId,
          'kind': 'claude-code',
          'title': 't',
          'createdAt': '2027-01-01T00:00:00.000Z',
          'updatedAt': '2027-01-01T00:00:00.000Z',
          'status': 'idle',
        });
      },
    );
    expect(created.isDsh, isFalse);
    expect(created.id, 'conv-9');
    expect(created.workspaceId, 'ws-canonical');
  });

  test('创建失败原样抛错', () async {
    await expectLater(
      createSessionCore(
        request: const CreateConversationRequest(workspaceId: 'ws-1', target: DshTarget()),
        workspacePath: null,
        createDshSession: ({cwd}) async => throw StateError('engine down'),
        selectDshModel: (id, m) async {},
        createAgentConversation: ({required workspaceId, required agentId, model, permissionMode, effort}) async =>
            throw StateError('no'),
      ),
      throwsA(isA<StateError>()),
    );
  });
}
