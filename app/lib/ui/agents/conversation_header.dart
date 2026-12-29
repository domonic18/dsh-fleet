import 'package:material_ui/material_ui.dart';

import '../../client/dto.dart';
import 'capsules.dart';
import 'effort_picker.dart';
import 'session_header.dart';

/// 对话头部：浮动标题胶囊（标题 + 状态点 + Agent）｜模型/思考深度胶囊 + 详情面板 + 操作菜单
class ConversationHeader extends StatelessWidget {
  const ConversationHeader({
    required this.conversation,
    required this.agent,
    required this.panelOpen,
    required this.onRename,
    required this.onDetail,
    required this.onDelete,
    required this.onTogglePanel,
    this.onModel,
    this.onEffort,
    super.key,
  });

  final ConversationRecord conversation;
  final CatalogItem? agent;
  final bool panelOpen;
  final VoidCallback onRename;
  final VoidCallback onDetail;
  final VoidCallback onDelete;
  final VoidCallback onTogglePanel;
  // 为空（ACP / 无 Agent）时隐藏模型胶囊；回调带胶囊锚点，菜单在其下方展开
  final void Function(Rect anchor)? onModel;
  // 为空（ACP / 无思考深度可选）时隐藏思考深度胶囊
  final void Function(Rect anchor)? onEffort;

  @override
  Widget build(BuildContext context) {
    final agent = this.agent;
    final onModel = this.onModel;
    final onEffort = this.onEffort;
    final model = agent == null || onModel == null ? null : effectiveModel(conversation, agent);
    final effort = agent == null || onEffort == null || agent.efforts.isEmpty ? null : effectiveEffortLabel(conversation, agent);
    return SessionHeaderBar(
      title: conversation.title.isEmpty ? '新对话' : conversation.title,
      status: conversation.status,
      subtitle: '${agent?.label ?? conversation.agentId} · ${conversation.kind}',
      panelOpen: panelOpen,
      onRename: onRename,
      onDetail: onDetail,
      deleteLabel: '删除对话',
      onDelete: onDelete,
      onTogglePanel: onTogglePanel,
      model: model,
      onModel: onModel,
      effort: effort,
      onEffort: onEffort,
    );
  }
}
