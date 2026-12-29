import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../client/dto_dsh.dart';
import '../../client/sse.dart' show SseStatus;
import '../../client/turn_usage.dart';
import '../../state/detail_data.dart';
import '../../state/detail_panel.dart';
import '../../state/dsh_projection.dart';
import '../../state/dsh_state.dart';
import '../../state/prefs.dart';
import '../../state/timeline.dart';
import '../../state/turn_groups.dart';
import '../agents/cards.dart';
import '../agents/capsules.dart';
import '../agents/list_groups.dart';
import '../agents/retry_row.dart';
import '../agents/session_actions.dart';
import '../agents/session_header.dart';
import '../agents/todo_bar.dart';
import '../agents/turn_summary_card.dart';
import '../common/composer.dart';
import '../common/guard.dart';
import '../common/queue_chip.dart';
import '../common/widgets.dart';
import 'dsh_detail_dialog.dart';
import 'dsh_pickers.dart';

class DshSessionView extends ConsumerStatefulWidget {
  const DshSessionView({required this.sessionId, super.key});

  final String sessionId;

  @override
  ConsumerState<DshSessionView> createState() => _DshSessionViewState();
}

class _DshSessionViewState extends ConsumerState<DshSessionView> {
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
    await guardApi(context, () => ref.read(dshSessionProvider(widget.sessionId).notifier).prompt(text));
  }

  Future<void> _retry(TurnGroup group) async {
    final text = group.user?.text.trim() ?? '';
    if (text.isEmpty) return;
    await guardApi(context, () => ref.read(dshSessionProvider(widget.sessionId).notifier).prompt(text));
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

  // 回合 → 行：与外部 Agent 对话页同构（用户气泡、可见条目、过程摘要折叠、统计脚注、失败重试）
  List<Widget> _rows(List<TurnGroup> groups, bool running) {
    void respond(String requestId, Map<String, dynamic> decision) {}
    Widget card(TimelineEntry entry, {TurnUsage? usage, int toolCount = 0}) => TimelineCard(
      entry,
      conversationId: widget.sessionId,
      onRespond: respond,
      conversationRunning: running,
      usage: usage,
      toolCount: toolCount,
    );
    final rows = <Widget>[];
    for (final group in groups) {
      if (group.user case final user?) rows.add(card(user));
      ItemEntry? lastAssistant;
      for (final entry in group.visible.whereType<ItemEntry>()) {
        if (entry.item.kind == 'assistant') lastAssistant = entry;
      }
      for (final entry in group.visible) {
        final withUsage = group.finished && group.usage != null && identical(entry, lastAssistant);
        rows.add(card(entry, usage: withUsage ? group.usage : null, toolCount: group.toolCount));
      }
      if (group.process.isNotEmpty) {
        rows.add(TurnSummaryCard(group, conversationId: widget.sessionId, onRespond: respond, conversationRunning: running));
      }
    }
    final retry = retryableGroup(groups, conversationRunning: running);
    if (retry != null) rows.add(RetryRow(onRetry: () => _retry(retry)));
    return rows;
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(dshSessionProvider(widget.sessionId));
    if (state == null) return const Center(child: CircularProgressIndicator());
    if (state.fatal != null) return EmptyView(state.fatal!, icon: Icons.cloud_off);
    final projection = state.projection!;
    final entries = projection.entries;
    if (entries.length != _lastEntryCount) {
      _lastEntryCount = entries.length;
      _scrollToBottom();
    }
    final running = projection.running;
    final theme = Theme.of(context);
    final panelOpen = ref.watch(detailPanelProvider.select((panel) => panel.open));
    final modelCatalog = ref.watch(dshModelsProvider).value;
    final permissionCatalog = ref.watch(dshPermissionsProvider).value;
    final groups = groupTurns(entries, conversationRunning: running);
    final rows = _rows(groups, running);
    final todos = groups.lastOrNull?.todos;
    final efforts = dshEffortsFor(modelCatalog, projection.modelRef);
    final summary = SessionSummary(sessionId: widget.sessionId, title: projection.title, cwd: projection.workingDirectory);
    return Column(
      children: [
        SessionHeaderBar(
          title: projection.title?.isNotEmpty == true ? projection.title! : shortSessionId(widget.sessionId),
          status: running ? 'running' : 'idle',
          subtitle: 'DeepSeek 原生 · dsh',
          panelOpen: panelOpen,
          onModel: (anchor) => pickDshModelFlow(context, ref, widget.sessionId, anchor),
          model: dshModelLabel(modelCatalog, projection.modelRef),
          onEffort: efforts.isEmpty ? null : (anchor) => pickDshEffortFlow(context, ref, widget.sessionId, anchor),
          effort: efforts.isEmpty ? null : dshEffortLabel(modelCatalog, projection.modelRef),
          onRename: () => renameSessionFlow(context, ref, summary),
          onDetail: () => showDshDetailDialog(
            context,
            sessionId: widget.sessionId,
            projection: projection,
            data: DetailData.from(entries, conversationRunning: running),
            modelLabel: dshModelLabel(modelCatalog, projection.modelRef),
            effortLabel: dshEffortLabel(modelCatalog, projection.modelRef),
            permissionLabel: dshPermissionLabel(permissionCatalog, projection.permissionPreset),
          ),
          deleteLabel: '归档会话',
          onDelete: () => archiveSessionFlow(context, ref, summary),
          onTogglePanel: () => ref.read(detailPanelProvider.notifier).toggle(),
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
        _ComposerArea(
          controller: _inputController,
          projection: projection,
          permissionCatalog: permissionCatalog,
          running: running,
          enterSends: ref.watch(prefsProvider.select((prefs) => prefs.enterSends)),
          onSend: _send,
          onCancel: () => guardApi(context, () => ref.read(dshSessionProvider(widget.sessionId).notifier).cancel()),
          onPermission: (anchor) => pickDshPermissionFlow(context, ref, widget.sessionId, anchor),
          onWithdrawQueue: () => guardApi(context, () => ref.read(dshSessionProvider(widget.sessionId).notifier).clearQueue()),
        ),
      ],
    );
  }
}

/// DSH 输入区：权限胶囊 + 排队 chip + 输入框，与时间线同宽（720）居中
class _ComposerArea extends StatelessWidget {
  const _ComposerArea({
    required this.controller,
    required this.projection,
    required this.permissionCatalog,
    required this.running,
    required this.enterSends,
    required this.onSend,
    required this.onCancel,
    required this.onPermission,
    required this.onWithdrawQueue,
  });

  final TextEditingController controller;
  final DshProjection projection;
  final DshPermissionCatalog? permissionCatalog;
  final bool running;
  final bool enterSends;
  final VoidCallback onSend;
  final VoidCallback onCancel;
  final void Function(Rect anchor) onPermission;
  final VoidCallback onWithdrawQueue;

  @override
  Widget build(BuildContext context) {
    final preset = projection.permissionPreset ?? permissionCatalog?.defaultPreset;
    final showPermission = projection.permissionPreset != null || (permissionCatalog?.options.isNotEmpty ?? false);
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 720),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            if (showPermission)
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 4, 16, 0),
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: SessionCapsule(
                    icon: Icons.shield_outlined,
                    label: dshPermissionLabel(permissionCatalog, projection.permissionPreset),
                    onPressed: running || permissionCatalog == null ? null : onPermission,
                    dangerous: dshDangerousPresets.contains(preset),
                  ),
                ),
              ),
            if (projection.queue.isNotEmpty)
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 4, 16, 0),
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: QueueChip(count: projection.queue.length, onWithdraw: onWithdrawQueue),
                ),
              ),
            PromptComposer(
              controller: controller,
              running: running,
              enterSends: enterSends,
              onSend: onSend,
              onCancel: onCancel,
              hint: '给 DeepSeek 原生会话发消息…',
            ),
          ],
        ),
      ),
    );
  }
}
