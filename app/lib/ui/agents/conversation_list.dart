import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../client/dto.dart';
import '../../state/app_state.dart';
import '../common/guard.dart';
import '../common/widgets.dart';
import 'conversation_actions.dart';
import 'list_groups.dart';

class ConversationList extends ConsumerStatefulWidget {
  const ConversationList({
    required this.conversations,
    required this.selectedId,
    required this.onSelect,
    required this.onDeleted,
    this.agentLabel,
    super.key,
  });

  final List<ConversationRecord> conversations;
  final String? selectedId;
  final void Function(String id) onSelect;
  final void Function(String id) onDeleted;
  // 目录里查不到 Agent（已删条目）返回 null，副标题只显示时间
  final String? Function(String agentId)? agentLabel;

  @override
  ConsumerState<ConversationList> createState() => _ConversationListState();
}

class _ConversationListState extends ConsumerState<ConversationList> {
  String _query = '';

  Future<void> _togglePin(ConversationRecord conversation) async {
    await guardApi(
      context,
      () => ref.read(appStateProvider.notifier).pinConversation(conversation.id, conversation.pinned != true),
    );
  }

  // 「时刻 · Agent 名称」副标题；两者都缺就不占一行
  Widget? _subtitle(ConversationRecord conversation, TextStyle style) {
    final clock = formatClock(conversation.updatedAt);
    final agent = widget.agentLabel?.call(conversation.agentId);
    final parts = [if (clock.isNotEmpty) clock, if (agent != null && agent.isNotEmpty) agent];
    if (parts.isEmpty) return null;
    return Text(parts.join(' · '), style: style, overflow: TextOverflow.ellipsis);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final sections = buildSections(widget.conversations, query: _query);
    final subtitleStyle = theme.textTheme.labelSmall?.copyWith(color: scheme.onSurfaceVariant) ?? TextStyle(fontSize: 11, color: scheme.onSurfaceVariant);
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 8, 12, 4),
          child: TextField(
            style: theme.textTheme.bodySmall,
            decoration: InputDecoration(
              labelText: '搜索对话',
              floatingLabelBehavior: FloatingLabelBehavior.never,
              isDense: true,
              filled: true,
              fillColor: scheme.surfaceContainerLow,
              prefixIcon: Icon(Icons.search, size: 18, color: scheme.onSurfaceVariant),
              border: OutlineInputBorder(borderSide: BorderSide.none, borderRadius: BorderRadius.circular(10)),
            ),
            onChanged: (value) => setState(() => _query = value),
          ),
        ),
        Expanded(
          child: sections.isEmpty
              ? EmptyView(
                  widget.conversations.isEmpty ? '暂无对话' : '没有匹配的对话',
                  icon: widget.conversations.isEmpty ? Icons.forum_outlined : Icons.search_off,
                )
              : ListView.builder(
                  padding: const EdgeInsets.only(bottom: 8),
                  itemCount: sections.length,
                  itemBuilder: (context, index) {
                    final section = sections[index];
                    return Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        SectionLabel(section.label),
                        for (final conversation in section.conversations)
                          ListTile(
                            dense: true,
                            selected: conversation.id == widget.selectedId,
                            leading: Padding(
                              padding: const EdgeInsets.only(bottom: 2),
                              child: StatusDot(conversation.status),
                            ),
                            title: Row(
                              children: [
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
                            subtitle: _subtitle(conversation, subtitleStyle),
                            trailing: PopupMenuButton<String>(
                              tooltip: '对话操作',
                              iconSize: 16,
                              padding: EdgeInsets.zero,
                              onSelected: (action) {
                                if (action == 'pin') _togglePin(conversation);
                                if (action == 'rename') renameConversationFlow(context, ref, conversation);
                                if (action == 'delete') {
                                  deleteConversationFlow(context, ref, conversation, onDeleted: () => widget.onDeleted(conversation.id));
                                }
                              },
                              itemBuilder: (context) => [
                                PopupMenuItem(value: 'pin', child: Text(conversation.pinned == true ? '取消置顶' : '置顶')),
                                const PopupMenuItem(value: 'rename', child: Text('重命名')),
                                const PopupMenuItem(value: 'delete', child: Text('删除对话')),
                              ],
                            ),
                            onTap: () => widget.onSelect(conversation.id),
                          ),
                      ],
                    );
                  },
                ),
        ),
      ],
    );
  }
}
