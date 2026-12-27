import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../client/dto.dart';
import '../../client/sse.dart' show SseStatus;
import '../../state/app_state.dart';
import '../../state/conversation.dart';
import '../common/composer.dart';
import '../common/guard.dart';
import '../common/widgets.dart';
import 'cards.dart';
import 'dialogs.dart';

class ConversationView extends ConsumerStatefulWidget {
  const ConversationView({required this.conversationId, required this.onDeleted, super.key});

  final String conversationId;
  final VoidCallback onDeleted;

  @override
  ConsumerState<ConversationView> createState() => _ConversationViewState();
}

class _ConversationViewState extends ConsumerState<ConversationView> {
  final _inputController = TextEditingController();
  final _scrollController = ScrollController();
  int _lastEntryCount = 0;

  @override
  void dispose() {
    _inputController.dispose();
    _scrollController.dispose();
    super.dispose();
  }

  Future<void> _send() async {
    final text = _inputController.text.trim();
    if (text.isEmpty) return;
    _inputController.clear();
    await guardApi(context, () => ref.read(conversationProvider(widget.conversationId).notifier).prompt(text));
  }

  Future<void> _rename(ConversationRecord conversation) async {
    final title = await showRenameDialog(context, conversation.title);
    if (title == null || title.isEmpty || title == conversation.title) return;
    if (!mounted) return;
    await guardApi(context, () => ref.read(appStateProvider.notifier).renameConversation(conversation.id, title));
  }

  Future<void> _configureModel(ConversationRecord conversation) async {
    final model = await showModelDialog(context, conversation.model);
    if (model == null || model == (conversation.model ?? '')) return;
    if (!mounted) return;
    await guardApi(
      context,
      () => ref.read(appStateProvider.notifier).configureConversation(conversation.id, model: model),
    );
  }

  Future<void> _delete(ConversationRecord conversation) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('删除对话'),
        content: Text('确定删除「${conversation.title}」？事件记录将一并删除。'),
        actions: [
          TextButton(onPressed: () => Navigator.of(context).pop(false), child: const Text('取消')),
          FilledButton(onPressed: () => Navigator.of(context).pop(true), child: const Text('删除')),
        ],
      ),
    );
    if (confirmed != true) return;
    if (!mounted) return;
    await guardApi(context, () async {
      await ref.read(appStateProvider.notifier).deleteConversation(conversation.id);
      widget.onDeleted();
    });
  }

  void _scrollToBottom() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!_scrollController.hasClients) return;
      _scrollController.jumpTo(_scrollController.position.maxScrollExtent);
    });
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(conversationProvider(widget.conversationId));
    final conversation = state?.conversation;
    if (state == null || conversation == null) {
      return state?.fatal != null
          ? EmptyView(state!.fatal!, icon: Icons.cloud_off)
          : const Center(child: CircularProgressIndicator());
    }
    final timeline = state.timeline!;
    final entries = timeline.entries;
    if (entries.length != _lastEntryCount) {
      _lastEntryCount = entries.length;
      _scrollToBottom();
    }
    final running = conversation.status == 'running';
    final appState = ref.watch(appStateProvider).value;
    final agent = appState?.catalog.where((item) => item.id == conversation.agentId).firstOrNull;
    return Column(
      children: [
        _Header(
          conversation: conversation,
          agent: agent,
          running: running,
          onRename: () => _rename(conversation),
          onDelete: () => _delete(conversation),
          onModel: () => _configureModel(conversation),
        ),
        if (state.sseStatus == SseStatus.offline)
          MaterialBanner(
            content: const Text('连接已断开，正在重连…', style: TextStyle(fontSize: 13)),
            leading: const Icon(Icons.wifi_off, size: 18),
            actions: const [SizedBox.shrink()],
          ),
        if (state.notice != null)
          MaterialBanner(
            content: Text(state.notice!, style: const TextStyle(fontSize: 13)),
            leading: const Icon(Icons.campaign_outlined, size: 18),
            actions: const [SizedBox.shrink()],
          ),
        Expanded(
          child: entries.isEmpty
              ? const EmptyView('发一条消息开始对话', icon: Icons.chat_bubble_outline)
              : ListView.builder(
                  controller: _scrollController,
                  padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                  itemCount: entries.length,
                  itemBuilder: (context, index) => TimelineCard(
                    entries[index],
                    onRespond: (requestId, decision) => guardApi(
                      context,
                      () => ref.read(conversationProvider(widget.conversationId).notifier).respond(requestId, decision),
                    ),
                    conversationRunning: running,
                  ),
                ),
        ),
        PromptComposer(
          controller: _inputController,
          running: running,
          onSend: _send,
          onCancel: () => guardApi(
            context,
            () => ref.read(conversationProvider(widget.conversationId).notifier).cancel(),
          ),
        ),
      ],
    );
  }
}

class _Header extends StatelessWidget {
  const _Header({
    required this.conversation,
    required this.agent,
    required this.running,
    required this.onRename,
    required this.onDelete,
    required this.onModel,
  });

  final ConversationRecord conversation;
  final CatalogItem? agent;
  final bool running;
  final void Function() onRename;
  final void Function() onDelete;
  final void Function() onModel;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 8, 4),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Flexible(
                      child: Text(
                        conversation.title.isEmpty ? '新对话' : conversation.title,
                        style: Theme.of(context).textTheme.titleMedium,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    const SizedBox(width: 8),
                    StatusChip(conversation.status),
                  ],
                ),
                const SizedBox(height: 4),
                Row(
                  children: [
                    Text(agent?.label ?? conversation.agentId, style: const TextStyle(fontSize: 12, color: Colors.grey)),
                    const SizedBox(width: 12),
                    TextButton(
                      onPressed: running ? null : onModel,
                      style: TextButton.styleFrom(padding: EdgeInsets.zero, minimumSize: Size.zero),
                      child: Text(
                        conversation.model == null ? '模型：默认' : '模型：${conversation.model}',
                        style: const TextStyle(fontSize: 12),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
          PopupMenuButton<String>(
            tooltip: '对话操作',
            onSelected: (action) {
              if (action == 'rename') onRename();
              if (action == 'delete') onDelete();
            },
            itemBuilder: (context) => const [
              PopupMenuItem(value: 'rename', child: Text('重命名')),
              PopupMenuItem(value: 'delete', child: Text('删除对话')),
            ],
          ),
        ],
      ),
    );
  }
}
