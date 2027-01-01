import '../client/dto_dsh.dart';

/// 新建会话发给谁：外部 Agent（走 Agent 服务）或 DSH 引擎
sealed class NewSessionTarget {
  const NewSessionTarget();
}

final class AgentTarget extends NewSessionTarget {
  const AgentTarget(this.agentId);

  final String agentId;

  @override
  bool operator ==(Object other) => other is AgentTarget && other.agentId == agentId;

  @override
  int get hashCode => agentId.hashCode;
}

final class DshTarget extends NewSessionTarget {
  const DshTarget();

  @override
  bool operator ==(Object other) => other is DshTarget;

  @override
  int get hashCode => 0;
}

class CreateConversationRequest {
  const CreateConversationRequest({
    required this.workspaceId,
    required this.target,
    this.model,
    this.permissionMode,
    this.effort,
    this.dshModel,
  });

  final String workspaceId;
  final NewSessionTarget target;
  final String? model;
  final String? permissionMode;
  final String? effort;
  final DshModelRef? dshModel;
}
