import '../client/dto.dart';
import 'new_session_request.dart';

/// 创建本体后的统一结果：选中态、首条 prompt 与页面关闭由调用方决定
class CreatedSessionRef {
  const CreatedSessionRef.dsh({required this.id, required this.workspaceId}) : isDsh = true;
  const CreatedSessionRef.conversation({required this.id, required this.workspaceId}) : isDsh = false;

  final String id;
  final String workspaceId;
  final bool isDsh;
}

typedef DshSessionCreator = Future<SessionSummary> Function({String? cwd});
typedef DshModelSelector = Future<void> Function(String sessionId, DshModelRef model);
typedef AgentConversationCreator = Future<ConversationRecord> Function({
  required String workspaceId,
  required String agentId,
  String? model,
  String? permissionMode,
  String? effort,
});

/// 「创建 DSH / 外部对话本体」的唯一纯 Dart 用例：create_dialog 与 new_chat_page 共用
Future<CreatedSessionRef> createSessionCore({
  required CreateConversationRequest request,
  required String? workspacePath,
  required DshSessionCreator createDshSession,
  required DshModelSelector selectDshModel,
  required AgentConversationCreator createAgentConversation,
}) async {
  switch (request.target) {
    case DshTarget():
      final session = await createDshSession(cwd: workspacePath);
      final model = request.dshModel;
      if (model != null) await selectDshModel(session.sessionId, model);
      return CreatedSessionRef.dsh(id: session.sessionId, workspaceId: request.workspaceId);
    case AgentTarget(:final agentId):
      final conversation = await createAgentConversation(
        workspaceId: request.workspaceId,
        agentId: agentId,
        model: request.model,
        permissionMode: request.permissionMode,
        effort: request.effort,
      );
      return CreatedSessionRef.conversation(id: conversation.id, workspaceId: conversation.workspaceId);
  }
}
