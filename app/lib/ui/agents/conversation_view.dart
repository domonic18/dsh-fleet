import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../client/dto.dart';
import '../../client/file_picker.dart';
import '../../client/sse.dart' show SseStatus;
import '../../state/app_state.dart';
import '../../state/conversation.dart';
import '../../state/pending_attachments.dart';
import '../../state/prefs.dart';
import '../../state/turn_groups.dart';
import '../common/guard.dart';
import 'composer_area.dart';
import 'conversation_config.dart';
import 'list_groups.dart';
import 'session_scaffold.dart';
import 'turn_rows.dart';

// 标题 / 模型 / 重命名 / 详情 / 删除都在外壳标题栏；这里只有横幅、时间线、输入区与底注
class ConversationView extends ConsumerStatefulWidget {
  const ConversationView({required this.conversationId, super.key});

  final String conversationId;

  @override
  ConsumerState<ConversationView> createState() => _ConversationViewState();
}

class _ConversationViewState extends ConsumerState<ConversationView> with SessionInput {
  @override
  void initState() {
    super.initState();
    bindDraft(widget.conversationId);
  }

  // 发送成功才清待发区：失败时附件仍在暂存，用户可直接重试
  Future<void> _send() async {
    final attachments = ref.read(pendingAttachmentsProvider(widget.conversationId).notifier);
    final pending = ref.read(pendingAttachmentsProvider(widget.conversationId)).items;
    final text = inputController.text.trim();
    if (text.isEmpty && pending.isEmpty) return;
    final ids = pending.map((attachment) => attachment.id).toList();
    await send(() async {
      await ref.read(conversationProvider(widget.conversationId).notifier).prompt(text, attachmentIds: ids);
      attachments.clear();
    });
  }

  // 选中即上传暂存；移除即删服务端文件。失败走 guardApi 的 SnackBar
  Future<void> _attach() async {
    await guardApi(context, () => ref.read(pendingAttachmentsProvider(widget.conversationId).notifier).attach());
  }

  // 输入框聚焦时粘贴剪贴板里的图片 / 文件：与选文件同一条附件链路
  Future<void> _pasteFiles(List<PickedFile> files) =>
      guardApi(context, () => ref.read(pendingAttachmentsProvider(widget.conversationId).notifier).attachFiles(files));

  Future<void> _removePending(AttachmentMeta attachment) =>
      guardApi(context, () => ref.read(pendingAttachmentsProvider(widget.conversationId).notifier).remove(attachment));

  void _respond(String requestId, Map<String, dynamic> decision) => guardApi(
    context,
    () => ref.read(conversationProvider(widget.conversationId).notifier).respond(requestId, decision),
  );

  // 重试 = 原样重发本回合用户消息；附件 id 指向仍在暂存目录的文件，缺失由服务端报错
  Future<void> _retry(TurnGroup group) async {
    final user = group.user;
    if (user == null) return;
    await send(
      () => ref
          .read(conversationProvider(widget.conversationId).notifier)
          .prompt(user.text, attachmentIds: user.attachments.map((attachment) => attachment.id).toList()),
      clearInput: false,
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
      return sessionLoadingOrFatal(state?.fatal, () => ref.invalidate(conversationProvider(widget.conversationId)));
    }
    final entries = state.timeline!.entries;
    final running = conversation.status == ConversationStatus.running;
    final appState = ref.watch(appStateProvider).value;
    final agent = appState?.catalog.byId(conversation.agentId);
    final groups = groupTurns(entries, conversationRunning: running);
    final rows = _rows(groups, running);
    final todos = groups.lastOrNull?.todos;
    final attachments = ref.watch(pendingAttachmentsProvider(widget.conversationId));
    return SessionScaffold(
      offline: state.sseStatus == SseStatus.offline,
      notice: state.notice,
      rows: rows,
      snap: snap,
      running: running,
      todos: todos,
      caption: '本机 · ${captionLocation(appState, workspaceId: conversation.workspaceId)}',
      composer: ComposerArea(
        controller: inputController,
        conversation: conversation,
        agent: agent,
        running: running,
        pending: attachments.items,
        uploading: attachments.uploading,
        enterSends: ref.watch(prefsProvider.select((prefs) => prefs.enterSends)),
        onSend: _send,
        onCancel: () =>
            guardApi(context, () => ref.read(conversationProvider(widget.conversationId).notifier).cancel()),
        onMode: (agent, anchor) => pickConversationMode(context, ref, conversation, agent, anchor),
        onEffort: (agent, anchor) => pickConversationEffort(context, ref, conversation, agent, anchor),
        onRemovePending: _removePending,
        onAttach: agent?.attachments == false ? null : _attach,
        onPasteFiles: agent?.attachments == false ? null : _pasteFiles,
        onWithdrawQueue: () =>
            guardApi(context, () => ref.read(conversationProvider(widget.conversationId).notifier).clearQueue()),
      ),
    );
  }
}
