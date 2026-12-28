import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../client/attachment_api.dart';
import '../../client/dto.dart';
import '../../client/file_picker.dart';
import '../../client/sse.dart' show SseStatus;
import '../../state/app_state.dart';
import '../../state/conversation.dart';
import '../common/composer.dart';
import '../common/guard.dart';
import '../common/widgets.dart';
import 'attachment_chips.dart';
import 'capsules.dart';
import 'cards.dart';
import 'conversation_actions.dart';
import 'detail_dialog.dart';
import 'mode_sheet.dart';
import 'model_sheet.dart';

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
  final List<AttachmentMeta> _pending = [];
  bool _uploading = false;
  int _lastEntryCount = 0;

  @override
  void dispose() {
    _inputController.dispose();
    _scrollController.dispose();
    super.dispose();
  }

  // 发送成功才清待发区：失败时附件仍在暂存，用户可直接重试
  Future<void> _send() async {
    final text = _inputController.text.trim();
    if (text.isEmpty && _pending.isEmpty) return;
    final ids = _pending.map((attachment) => attachment.id).toList();
    _inputController.clear();
    await guardApi(context, () async {
      await ref.read(conversationProvider(widget.conversationId).notifier).prompt(text, attachmentIds: ids);
      if (mounted) setState(_pending.clear);
    });
  }

  // 选中即上传暂存；移除即删服务端文件。失败走 guardApi 的 SnackBar
  Future<void> _attach() async {
    setState(() => _uploading = true);
    try {
      final files = await pickFiles();
      for (final file in files) {
        if (!mounted) return;
        _pending.add(await uploadAttachment(widget.conversationId, file));
      }
    } finally {
      if (mounted) setState(() => _uploading = false);
    }
  }

  Future<void> _removePending(AttachmentMeta attachment) async {
    _pending.remove(attachment);
    setState(() {});
    await guardApi(context, () => removeAttachment(widget.conversationId, attachment.id));
  }

  // 弹层返回 null = 取消，'' = 恢复默认；服务端杀进程惰性重建，下条消息生效
  Future<void> _pickModel(ConversationRecord conversation, CatalogItem agent) async {
    final selection = await showModelSheet(context, agent: agent, current: conversation.model);
    if (selection == null || selection == (conversation.model ?? '')) return;
    if (!mounted) return;
    await guardApi(
      context,
      () => ref.read(appStateProvider.notifier).configureConversation(conversation.id, model: selection),
    );
  }

  Future<void> _pickMode(ConversationRecord conversation, CatalogItem agent) async {
    final selection = await showModeSheet(context, agent: agent, current: conversation.permissionMode);
    if (selection == null || selection == (conversation.permissionMode ?? '')) return;
    if (!mounted) return;
    await guardApi(
      context,
      () => ref.read(appStateProvider.notifier).configureConversation(conversation.id, permissionMode: selection),
    );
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
          onRename: () => renameConversationFlow(context, ref, conversation),
          onDetail: () => showConversationDetailDialog(
            context,
            conversation: conversation,
            agent: agent,
            workspaceName: appState?.workspaces.where((workspace) => workspace.id == conversation.workspaceId).firstOrNull?.name,
          ),
          onDelete: () => deleteConversationFlow(context, ref, conversation, onDeleted: widget.onDeleted),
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
                    conversationId: widget.conversationId,
                    onRespond: (requestId, decision) => guardApi(
                      context,
                      () => ref.read(conversationProvider(widget.conversationId).notifier).respond(requestId, decision),
                    ),
                    conversationRunning: running,
                  ),
                ),
        ),
        if (agent != null)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 4),
            child: AgentCapsules(
              conversation: conversation,
              agent: agent,
              running: running,
              onModel: () => _pickModel(conversation, agent),
              onMode: () => _pickMode(conversation, agent),
            ),
          ),
        if (_pending.isNotEmpty || _uploading)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 0),
            child: Align(
              alignment: Alignment.centerLeft,
              child: _uploading
                  ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2))
                  : AttachmentChips(_pending, conversationId: widget.conversationId, onRemove: _removePending),
            ),
          ),
        PromptComposer(
          controller: _inputController,
          running: running,
          onSend: _send,
          onAttach: agent?.kind == 'codex' ? null : () => guardApi(context, _attach),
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
  const _Header({required this.conversation, required this.agent, required this.onRename, required this.onDetail, required this.onDelete});

  final ConversationRecord conversation;
  final CatalogItem? agent;
  final void Function() onRename;
  final void Function() onDetail;
  final void Function() onDelete;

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
                Text(agent?.label ?? conversation.agentId, style: const TextStyle(fontSize: 12, color: Colors.grey)),
              ],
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
