import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../client/attachment_api.dart';
import '../../client/dto.dart';
import '../../client/file_picker.dart';
import '../../client/sse.dart' show SseStatus;
import '../../state/app_state.dart';
import '../../state/conversation.dart';
import '../../state/detail_panel.dart';
import '../../state/prefs.dart';
import '../../state/turn_groups.dart';
import '../common/guard.dart';
import '../common/widgets.dart';
import 'capsules.dart';
import 'composer_area.dart';
import 'conversation_actions.dart';
import 'conversation_header.dart';
import 'detail_dialog.dart';
import 'effort_picker.dart';
import 'mode_picker.dart';
import 'model_picker.dart';
import 'todo_bar.dart';
import 'turn_rows.dart';

class ConversationView extends ConsumerStatefulWidget {
  const ConversationView({
    required this.conversationId,
    required this.onDeleted,
    required this.onRestored,
    this.conversationsOpen = false,
    this.onToggleConversations,
    super.key,
  });

  final String conversationId;
  final VoidCallback onDeleted;
  final VoidCallback onRestored;
  final bool conversationsOpen;
  final VoidCallback? onToggleConversations;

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

  // 菜单返回 null = 取消，'' = 恢复默认；服务端杀进程惰性重建，下条消息生效
  Future<void> _pickModel(ConversationRecord conversation, CatalogItem agent, Rect anchor) async {
    final selection = await showModelPicker(context, anchor: anchor, agent: agent, current: conversation.model);
    if (selection == null || selection == (conversation.model ?? '')) return;
    if (!mounted) return;
    await guardApi(
      context,
      () => ref.read(appStateProvider.notifier).configureConversation(conversation.id, model: selection),
    );
  }

  Future<void> _pickMode(ConversationRecord conversation, CatalogItem agent, Rect anchor) async {
    final selection = await showModePicker(context, anchor: anchor, agent: agent, current: conversation.permissionMode);
    if (selection == null || selection == (conversation.permissionMode ?? '')) return;
    if (!mounted) return;
    await guardApi(
      context,
      () => ref.read(appStateProvider.notifier).configureConversation(conversation.id, permissionMode: selection),
    );
  }

  Future<void> _pickEffort(ConversationRecord conversation, CatalogItem agent, Rect anchor) async {
    final selection = await showEffortPicker(
      context,
      anchor: anchor,
      agent: agent,
      current: conversation.effort,
      subtitle: effectiveModel(conversation, agent),
    );
    if (selection == null || selection == (conversation.effort ?? '')) return;
    if (!mounted) return;
    await guardApi(
      context,
      () => ref.read(appStateProvider.notifier).configureConversation(conversation.id, effort: selection),
    );
  }

  void _scrollToBottom() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!_scrollController.hasClients) return;
      final max = _scrollController.position.maxScrollExtent;
      // 几何异常（无限高条目）时别跳：跳到 infinity 会让整条时间线空白且再也滚不回来
      if (!max.isFinite) return;
      _scrollController.jumpTo(max);
    });
  }

  void _respond(String requestId, Map<String, dynamic> decision) => guardApi(
    context,
    () => ref.read(conversationProvider(widget.conversationId).notifier).respond(requestId, decision),
  );

  // 重试 = 原样重发本回合用户消息；附件 id 指向仍在暂存目录的文件，缺失由服务端报错
  Future<void> _retry(TurnGroup group) async {
    final user = group.user;
    if (user == null) return;
    await guardApi(
      context,
      () => ref
          .read(conversationProvider(widget.conversationId).notifier)
          .prompt(user.text, attachmentIds: user.attachments.map((attachment) => attachment.id).toList()),
    );
  }

  // 回合 → 行：用户气泡、可见条目、末尾的过程摘要卡；操作行（复制/时间/统计）只挂该回合最后一条助手回复
  List<Widget> _rows(List<TurnGroup> groups, bool running) => buildTurnRows(
    groups,
    conversationId: widget.conversationId,
    running: running,
    onRespond: _respond,
    onRetry: _retry,
  );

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
    final theme = Theme.of(context);
    final appState = ref.watch(appStateProvider).value;
    final panelOpen = ref.watch(detailPanelProvider.select((panel) => panel.open));
    final agent = appState?.catalog.where((item) => item.id == conversation.agentId).firstOrNull;
    final groups = groupTurns(entries, conversationRunning: running);
    final rows = _rows(groups, running);
    final todos = groups.lastOrNull?.todos;
    return Column(
      children: [
        ConversationHeader(
          conversation: conversation,
          agent: agent,
          panelOpen: panelOpen,
          onModel: agent == null || conversation.kind == acpKind ? null : (anchor) => _pickModel(conversation, agent, anchor),
          onRename: () => renameConversationFlow(context, ref, conversation),
          onDetail: () => showConversationDetailDialog(
            context,
            conversation: conversation,
            agent: agent,
            workspaceName: appState?.workspaces.where((workspace) => workspace.id == conversation.workspaceId).firstOrNull?.name,
          ),
          onDelete: () => deleteConversationFlow(context, ref, conversation, onDeleted: widget.onDeleted, onRestored: widget.onRestored),
          onTogglePanel: () => ref.read(detailPanelProvider.notifier).toggle(),
          conversationsOpen: widget.conversationsOpen,
          onToggleConversations: widget.onToggleConversations,
        ),
        if (state.sseStatus == SseStatus.offline)
          MaterialBanner(
            content: Text('连接已断开，正在重连…', style: theme.textTheme.bodySmall),
            leading: const Icon(Icons.wifi_off, size: 18),
            actions: const [SizedBox.shrink()],
          ),
        if (state.notice != null)
          MaterialBanner(
            content: Text(state.notice!, style: theme.textTheme.bodySmall),
            leading: const Icon(Icons.campaign_outlined, size: 18),
            actions: const [SizedBox.shrink()],
          ),
        Expanded(
          child: rows.isEmpty
              ? const EmptyView('发一条消息开始对话', icon: Icons.chat_bubble_outline)
              : ListView.builder(
                  controller: _scrollController,
                  padding: const EdgeInsets.symmetric(vertical: 8),
                  itemCount: rows.length,
                  itemBuilder: (context, index) => ReadingRow(rows[index]),
                ),
        ),
        if (todos != null)
          Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 720),
              child: TodoBar(todos, running: running),
            ),
          ),
        ComposerArea(
          controller: _inputController,
          conversation: conversation,
          agent: agent,
          running: running,
          pending: _pending,
          uploading: _uploading,
          enterSends: ref.watch(prefsProvider.select((prefs) => prefs.enterSends)),
          onSend: _send,
          onCancel: () => guardApi(context, () => ref.read(conversationProvider(widget.conversationId).notifier).cancel()),
          onMode: (catalogItem, anchor) => _pickMode(conversation, catalogItem, anchor),
          onEffort: (catalogItem, anchor) => _pickEffort(conversation, catalogItem, anchor),
          onRemovePending: _removePending,
          onAttach: agent?.kind == 'codex' ? null : () => guardApi(context, _attach),
          onWithdrawQueue: () => guardApi(
            context,
            () => ref.read(conversationProvider(widget.conversationId).notifier).clearQueue(),
          ),
        ),
      ],
    );
  }
}
