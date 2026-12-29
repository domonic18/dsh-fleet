import 'package:material_ui/material_ui.dart';

import '../../client/dto.dart';
import 'capsules.dart';
import 'session_header.dart';

/// 对话头部：浮动标题胶囊（标题 + 状态点 + Agent）｜模型胶囊 + 详情面板 + 操作菜单
class ConversationHeader extends StatelessWidget {
  const ConversationHeader({
    required this.conversation,
    required this.agent,
    required this.panelOpen,
    required this.onRename,
    required this.onDetail,
    required this.onDelete,
    required this.onTogglePanel,
    this.conversationsOpen = false,
    this.onToggleConversations,
    this.onModel,
    super.key,
  });

  final ConversationRecord conversation;
  final CatalogItem? agent;
  final bool panelOpen;
  final VoidCallback onRename;
  final VoidCallback onDetail;
  final VoidCallback onDelete;
  final VoidCallback onTogglePanel;
  final bool conversationsOpen;
  final VoidCallback? onToggleConversations;
  // 为空（ACP / 无 Agent）时隐藏模型胶囊；回调带胶囊锚点，菜单在其下方展开
  final void Function(Rect anchor)? onModel;

  @override
  Widget build(BuildContext context) {
    final agent = this.agent;
    final onModel = this.onModel;
    final model = agent == null || onModel == null ? null : effectiveModel(conversation, agent);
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
      conversationsOpen: conversationsOpen,
      onToggleConversations: onToggleConversations,
      model: model,
      onModel: onModel,
    );
  }
}
