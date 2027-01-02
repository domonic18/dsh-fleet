import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../client/dto.dart';
import '../../state/app_state.dart';
import '../../state/conversation.dart';
import '../../state/detail_data.dart';
import '../../state/dsh_state.dart';
import '../../state/session_selection.dart';
import '../agents/capsules.dart';
import '../agents/conversation_actions.dart';
import '../agents/conversation_config.dart';
import '../agents/detail/detail_dialog.dart';
import '../agents/im_pair_dialog.dart';
import '../agents/list_groups.dart';
import '../agents/session_actions.dart';
import '../dsh/dsh_detail_dialog.dart';
import '../dsh/dsh_picker_labels.dart';
import '../dsh/dsh_pickers.dart';
import 'title_bar.dart';
import 'title_bar_frame.dart';

class BotTab extends ConsumerWidget {
  const BotTab({required this.workspaceId, super.key});

  final String workspaceId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final name = ref.watch(appStateProvider.select((state) => state.value?.workspaces.byId(workspaceId)?.name));
    return SessionTitleTab(title: name ?? '新对话');
  }
}

typedef ConversationSnapshot = ({String? title, ConversationStatus? status, String? model});

// 标题栏按值订阅：DTO 无 ==，3s 轮询换新实例会让整条栏重建
ConversationSnapshot conversationSnapshot(AgentsState? data, String conversationId) {
  final record = data?.conversations.byId(conversationId);
  if (record == null || data == null) return (title: null, status: null, model: null);
  final agent = data.catalog.byId(record.agentId);
  return (
    title: conversationTitle(record),
    status: record.status,
    model: agent == null || record.kind == acpKind ? null : effectiveModel(record, agent),
  );
}

({ConversationRecord record, CatalogItem? agent, AgentsState data})? conversationContext(
  WidgetRef ref,
  String conversationId,
) {
  final data = ref.read(appStateProvider).value;
  final record = data?.conversations.byId(conversationId);
  if (data == null || record == null) return null;
  return (record: record, agent: data.catalog.byId(record.agentId), data: data);
}

class ConversationStrip extends ConsumerWidget {
  const ConversationStrip({required this.conversationId, required this.panelFits, super.key});

  final String conversationId;
  final bool panelFits;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final live = ref.watch(
      conversationProvider(conversationId)
          .select((state) => (status: state?.conversation?.status, title: state?.conversation?.title)),
    );
    final snapshot = ref.watch(appStateProvider.select((state) => conversationSnapshot(state.value, conversationId)));
    return StripFrame(
      tab: SessionTitleTab(
        title: nonEmpty(live.title) ?? snapshot.title ?? '新对话',
        status: live.status ?? snapshot.status ?? ConversationStatus.idle,
      ),
      actions: [
        if (snapshot.model != null)
          HeaderPill(label: snapshot.model!, onTap: (anchor) => _pickModel(context, ref, conversationId, anchor)),
        PanelToggle(fits: panelFits),
        sessionMenu(
          deleteLabel: '删除对话',
          onRename: () {
            final found = conversationContext(ref, conversationId);
            if (found != null) renameConversationFlow(context, ref, found.record);
          },
          onDetail: () => _showDetail(context, ref, conversationId),
          onDelete: () => _delete(context, ref, conversationId),
          onImPair: () {
            final found = conversationContext(ref, conversationId);
            if (found != null) showImPairDialog(context, found.record);
          },
        ),
      ],
    );
  }

  Future<void> _pickModel(BuildContext context, WidgetRef ref, String conversationId, Rect anchor) async {
    final found = conversationContext(ref, conversationId);
    final agent = found?.agent;
    if (found == null || agent == null) return;
    await pickConversationModel(context, ref, found.record, agent, anchor);
  }

  void _showDetail(BuildContext context, WidgetRef ref, String conversationId) {
    final found = conversationContext(ref, conversationId);
    if (found == null) return;
    showConversationDetailDialog(
      context,
      conversation: found.record,
      agent: found.agent,
      workspaceName: found.data.workspaces.byId(found.record.workspaceId)?.name,
    );
  }

  void _delete(BuildContext context, WidgetRef ref, String conversationId) {
    final found = conversationContext(ref, conversationId);
    if (found == null) return;
    deleteConversationFlow(
      context,
      ref,
      found.record,
      onDeleted: () => ref.read(sessionSelectionProvider.notifier).forgetDeleted(conversationId),
      onRestored: () => ref.read(sessionSelectionProvider.notifier).restoreDeleted(conversationId),
    );
  }
}

class DshStrip extends ConsumerWidget {
  const DshStrip({required this.sessionId, required this.panelFits, super.key});

  final String sessionId;
  final bool panelFits;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final live = ref.watch(
      dshSessionProvider(sessionId).select(
        (state) => (
          status: ConversationStatus.ofRunning(state?.projection?.running ?? false),
          title: state?.projection?.title,
        ),
      ),
    );
    final listedTitle = ref.watch(dshStateProvider.select((state) => state.value?.sessions.byId(sessionId)?.title));
    final modelRef = ref.watch(dshSessionProvider(sessionId).select((state) => state?.projection?.modelRef));
    final modelLabel = dshModelLabel(ref.watch(dshModelsProvider).value, modelRef);
    return StripFrame(
      tab: SessionTitleTab(
        title: nonEmpty(live.title) ?? nonEmpty(listedTitle) ?? shortSessionId(sessionId),
        status: live.status,
      ),
      actions: [
        HeaderPill(label: modelLabel, onTap: (anchor) => pickDshModelFlow(context, ref, sessionId, anchor)),
        PanelToggle(fits: panelFits),
        sessionMenu(
          deleteLabel: '归档会话',
          onRename: () => renameSessionFlow(context, ref, _sessionSummary(ref, sessionId)),
          onDetail: () => _showDetail(context, ref, sessionId),
          onDelete: () => archiveSessionFlow(context, ref, _sessionSummary(ref, sessionId)),
        ),
      ],
    );
  }

  // 列表标题先于 SSE 快照到位（刚建/切过来时），projection 来了以它为准
  SessionSummary _sessionSummary(WidgetRef ref, String sessionId) {
    final projection = ref.read(dshSessionProvider(sessionId))?.projection;
    final listed = ref.read(dshStateProvider).value?.sessions.byId(sessionId);
    return SessionSummary(
      sessionId: sessionId,
      title: nonEmpty(projection?.title) ?? listed?.title,
      cwd: projection?.workingDirectory ?? listed?.cwd,
    );
  }

  void _showDetail(BuildContext context, WidgetRef ref, String sessionId) {
    final projection = ref.read(dshSessionProvider(sessionId))?.projection;
    if (projection == null) return;
    final catalog = ref.read(dshModelsProvider).value;
    showDshDetailDialog(
      context,
      sessionId: sessionId,
      projection: projection,
      data: DetailData.from(projection.entries, conversationRunning: projection.running),
      modelLabel: dshModelLabel(catalog, projection.modelRef),
      effortLabel: dshEffortLabel(catalog, projection.modelRef),
      permissionLabel: dshPermissionLabel(ref.read(dshPermissionsProvider).value, projection.permissionPreset),
    );
  }
}
