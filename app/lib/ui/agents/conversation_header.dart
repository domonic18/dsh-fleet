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
    final label = agent?.label ?? conversation.agentId;
    // 内置条目的展示名已等于类型（Claude Code / claude-code），不再重复拼类型
    final kindLabel = agentKindLabels[conversation.kind] ?? conversation.kind;
    final subtitle = kindLabel == label || conversation.kind == label ? label : '$label · ${conversation.kind}';
    return SessionHeaderBar(
      title: conversation.title.isEmpty ? '新对话' : conversation.title,
      status: conversation.status,
      subtitle: subtitle,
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
