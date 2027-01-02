import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../client/dto.dart';
import '../../../state/app_state.dart';
import '../../../state/conversation.dart';
import '../../../state/dsh_state.dart';
import '../../common/guard.dart';
import '../../dsh/dsh_labels.dart';
import '../agent_icons.dart';
import '../conversation_actions.dart';
import '../list_groups.dart';
import '../session_actions.dart';

/// 侧栏机器人分组里的对话行：Agent 图标 + 标题（未读点 / 置顶）+「时间 · Agent」+ 操作菜单
class ConversationRow extends ConsumerWidget {
  const ConversationRow({
    required this.conversation,
    required this.agentLabel,
    this.deviceName,
    required this.selected,
    required this.onTap,
    required this.onDeleted,
    this.onRestored,
    super.key,
  });

  final ConversationRecord conversation;
  // 目录里查不到 Agent（已删条目）为 null，副标题只显示时间
  final String? agentLabel;
  // M5：非本机对话副标题追加设备名
  final String? deviceName;
  final bool selected;
  final VoidCallback onTap;
  final void Function(String id) onDeleted;
  final void Function(String id)? onRestored;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final muted = theme.textTheme.labelSmall?.copyWith(color: scheme.onSurfaceVariant);
    final when = formatUpdatedLabel(conversation.updatedAt);
    final agent = agentLabel;
    final subtitle = [if (when.isNotEmpty) when, if (agent != null && agent.isNotEmpty) agent, ?deviceName].join(' · ');
    return ListTile(
      dense: true,
      contentPadding: const EdgeInsets.symmetric(horizontal: 6),
      selected: selected,
      leading: SessionLeadingIcon(conversation: conversation, selected: selected),
      title: Row(
        children: [
          if (conversation.unread) ...[
            Semantics(
              label: '未读',
              child: Container(
                width: 6,
                height: 6,
                decoration: BoxDecoration(color: scheme.primary, shape: BoxShape.circle),
              ),
            ),
            const SizedBox(width: 6),
          ],
          if (conversation.pinned == true) ...[
            Icon(Icons.push_pin, size: 12, color: scheme.onSurfaceVariant),
            const SizedBox(width: 4),
          ],
          Expanded(
            child: Text(
              conversationTitle(conversation),
              style: theme.textTheme.bodyMedium?.copyWith(fontSize: 13),
              overflow: TextOverflow.ellipsis,
            ),
          ),
        ],
      ),
      subtitle: subtitle.isEmpty ? null : Text(subtitle, style: muted, overflow: TextOverflow.ellipsis),
      trailing: PopupMenuButton<String>(
        tooltip: '对话操作',
        iconSize: 16,
        padding: EdgeInsets.zero,
        onSelected: (action) {
          if (action == 'pin') _togglePin(context, ref, conversation);
          if (action == 'rename') renameConversationFlow(context, ref, conversation);
          if (action == 'delete') {
            final restored = onRestored;
            deleteConversationFlow(
              context,
              ref,
              conversation,
              onDeleted: () => onDeleted(conversation.id),
              onRestored: restored == null ? null : () => restored(conversation.id),
            );
          }
        },
        itemBuilder: (context) => [
          PopupMenuItem(value: 'pin', child: Text(conversation.pinned == true ? '取消置顶' : '置顶')),
          const PopupMenuItem(value: 'rename', child: Text('重命名')),
          const PopupMenuItem(value: 'delete', child: Text('删除对话')),
        ],
      ),
      onTap: onTap,
    );
  }
}

Future<void> _togglePin(BuildContext context, WidgetRef ref, ConversationRecord conversation) async {
  await guardApi(
    context,
    () => ref.read(appStateProvider.notifier).pinConversation(conversation.id, conversation.pinned != true),
  );
}

/// 侧栏机器人分组里的 DSH 会话行：DSH 图标 + 标题（置顶）+「DSH」副标题 + 操作菜单
class DshSessionRow extends ConsumerWidget {
  const DshSessionRow({required this.session, required this.selected, required this.onTap, super.key});

  final SessionSummary session;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final muted = theme.textTheme.labelSmall?.copyWith(color: scheme.onSurfaceVariant);
    return ListTile(
      dense: true,
      contentPadding: const EdgeInsets.symmetric(horizontal: 6),
      selected: selected,
      leading: const AgentIcon.dsh(),
      title: Row(
        children: [
          if (session.pinned == true) ...[
            Icon(Icons.push_pin, size: 12, color: scheme.onSurfaceVariant),
            const SizedBox(width: 4),
          ],
          Expanded(
            child: Text(
              sessionTitle(session),
              style: theme.textTheme.bodyMedium?.copyWith(fontSize: 13),
              overflow: TextOverflow.ellipsis,
            ),
          ),
        ],
      ),
      subtitle: Text(dshAgentLabel, style: muted, overflow: TextOverflow.ellipsis),
      trailing: PopupMenuButton<String>(
        tooltip: '会话操作',
        iconSize: 16,
        padding: EdgeInsets.zero,
        onSelected: (action) {
          if (action == 'pin') {
            guardApi(
              context,
              () => ref.read(dshStateProvider.notifier).pinSession(session.sessionId, session.pinned != true),
            );
          }
          if (action == 'rename') renameSessionFlow(context, ref, session);
          if (action == 'archive') archiveSessionFlow(context, ref, session);
        },
        itemBuilder: (context) => [
          PopupMenuItem(value: 'pin', child: Text(session.pinned == true ? '取消置顶' : '置顶')),
          const PopupMenuItem(value: 'rename', child: Text('重命名')),
          const PopupMenuItem(value: 'archive', child: Text('归档会话')),
        ],
      ),
      onTap: onTap,
    );
  }
}

/// 选中对话以 SSE 实时状态为准（列表快照只在动作后刷新），其余用快照里的 status
class SessionLeadingIcon extends ConsumerWidget {
  const SessionLeadingIcon({required this.conversation, required this.selected, super.key});

  final ConversationRecord conversation;
  final bool selected;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final live = selected
        ? ref.watch(conversationProvider(conversation.id).select((state) => state?.conversation?.status))
        : null;
    return AgentIcon(
      agentId: conversation.agentId,
      kind: conversation.kind,
      running: (live ?? conversation.status) == ConversationStatus.running,
    );
  }
}
