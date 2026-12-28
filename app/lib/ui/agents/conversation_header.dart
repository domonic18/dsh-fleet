import 'package:material_ui/material_ui.dart';

import '../../client/dto.dart';
import '../common/widgets.dart';

class ConversationHeader extends StatelessWidget {
  const ConversationHeader({
    required this.conversation,
    required this.agent,
    required this.panelOpen,
    required this.onRename,
    required this.onDetail,
    required this.onDelete,
    required this.onTogglePanel,
    super.key,
  });

  final ConversationRecord conversation;
  final CatalogItem? agent;
  final bool panelOpen;
  final VoidCallback onRename;
  final VoidCallback onDetail;
  final VoidCallback onDelete;
  final VoidCallback onTogglePanel;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final muted = theme.textTheme.labelSmall?.copyWith(color: scheme.onSurfaceVariant);
    return Container(
      padding: const EdgeInsets.fromLTRB(16, 10, 8, 8),
      decoration: BoxDecoration(border: Border(bottom: BorderSide(color: scheme.outlineVariant))),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  conversation.title.isEmpty ? '新对话' : conversation.title,
                  style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w600),
                  overflow: TextOverflow.ellipsis,
                ),
                const SizedBox(height: 4),
                Row(
                  children: [
                    StatusDot(conversation.status),
                    const SizedBox(width: 6),
                    Text('${agent?.label ?? conversation.agentId} · ${conversation.kind}', style: muted, overflow: TextOverflow.ellipsis),
                  ],
                ),
              ],
            ),
          ),
          IconButton(
            tooltip: '对话详情面板',
            onPressed: onTogglePanel,
            iconSize: 20,
            icon: Icon(
              panelOpen ? Icons.view_sidebar : Icons.view_sidebar_outlined,
              color: panelOpen ? scheme.primary : null,
            ),
          ),
          PopupMenuButton<String>(
            tooltip: '对话操作',
            onSelected: (action) {
              if (action == 'rename') onRename();
              if (action == 'detail') onDetail();
              if (action == 'delete') onDelete();
            },
            itemBuilder: (context) => const [
              PopupMenuItem(value: 'rename', child: Text('重命名')),
              PopupMenuItem(value: 'detail', child: Text('详情')),
              PopupMenuItem(value: 'delete', child: Text('删除对话')),
            ],
          ),
        ],
      ),
    );
  }
}
