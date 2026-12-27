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
    super.key,
  });

  final List<ConversationRecord> conversations;
  final String? selectedId;
  final void Function(String id) onSelect;
  final void Function(String id) onDeleted;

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

  @override
  Widget build(BuildContext context) {
    final sections = buildSections(widget.conversations, query: _query);
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 6, 12, 6),
          child: TextField(
            decoration: const InputDecoration(
              labelText: '搜索对话',
              isDense: true,
              prefixIcon: Icon(Icons.search, size: 18),
              border: OutlineInputBorder(),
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
                            leading: StatusDot(conversation.status),
                            title: Row(
                              children: [
                                if (conversation.pinned == true) ...[
                                  const Icon(Icons.push_pin, size: 12, color: Colors.grey),
                                  const SizedBox(width: 4),
                                ],
                                Expanded(
                                  child: Text(
                                    conversationTitle(conversation),
                                    style: const TextStyle(fontSize: 13),
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                ),
                              ],
                            ),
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
