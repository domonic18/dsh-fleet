import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../client/dto.dart';
import '../../state/app_state.dart';
import '../../state/conversation.dart';
import '../../state/detail_data.dart';
import '../../state/detail_panel.dart';
import '../../state/dsh_state.dart';
import '../../state/file_preview.dart';
import '../../state/session_selection.dart';
import '../../state/shell_nav.dart';
import '../agents/capsules.dart';
import '../agents/conversation_actions.dart';
import '../agents/detail_dialog.dart';
import '../agents/list_groups.dart';
import '../agents/model_picker.dart';
import '../agents/session_actions.dart';
import '../common/guard.dart';
import '../common/panel_toggle.dart';
import '../dsh/dsh_detail_dialog.dart';
import '../dsh/dsh_pickers.dart';
import 'sidebar_frame.dart';
import 'title_bar.dart';

const _tabMaxWidth = 520.0;

String? _nonEmpty(String? value) => value == null || value.isEmpty ? null : value;

/// 工作台页的标题栏中段 + 右侧动作：按当前选中（对话 / DSH 会话 / 仅机器人 / 无）分派
class SessionTitleStrip extends ConsumerWidget {
  const SessionTitleStrip({required this.panelFits, super.key});

  final bool panelFits;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final selection = ref.watch(effectiveSelectionProvider);
    final conversationId = selection.conversationId;
    final sessionId = selection.sessionId;
    final workspaceId = selection.workspaceId;
    if (conversationId != null) return _ConversationStrip(conversationId: conversationId, panelFits: panelFits);
    if (sessionId != null) return _DshStrip(sessionId: sessionId, panelFits: panelFits);
    return _StripFrame(actions: const [], tab: workspaceId == null ? const SizedBox.shrink() : _BotTab(workspaceId: workspaceId));
  }
}

class SettingsTitleStrip extends StatelessWidget {
  const SettingsTitleStrip({super.key});

  @override
  Widget build(BuildContext context) {
    return const Align(alignment: Alignment.centerLeft, child: SessionTitleTab(title: '设置'));
  }
}

/// 标题胶囊 + 新建对话钮靠左（胶囊限宽截断），右侧动作靠右
class _StripFrame extends StatelessWidget {
  const _StripFrame({required this.tab, required this.actions});

  final Widget tab;
  final List<Widget> actions;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Expanded(
          child: Align(
            alignment: Alignment.centerLeft,
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                // 段被压窄（窗口小 + 两列侧栏）时胶囊跟着收短截断，别撑出段外
                Flexible(child: ConstrainedBox(constraints: const BoxConstraints(maxWidth: _tabMaxWidth), child: tab)),
                const SizedBox(width: 8),
                const NewChatButton(),
              ],
            ),
          ),
        ),
        ...actions,
      ],
    );
  }
}

class NewChatButton extends ConsumerWidget {
  const NewChatButton({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return SidebarIconButton(icon: Icons.add_rounded, tooltip: '新建对话', onPressed: () => ref.read(newChatRequestProvider.notifier).request());
  }
}

// 面板开着且放得下时它停靠，关闭钮在标题栏右段（DetailPanelHeader），内容标题栏不再放开关；
// 窗口放不下时开关保留但置灰，点得动却什么都不发生会让人以为坏了
class _PanelToggle extends ConsumerWidget {
  const _PanelToggle({required this.fits});

  final bool fits;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final open = ref.watch(detailPanelProvider.select((panel) => panel.open));
    if (open && fits) return const SizedBox.shrink();
    final previewOpen = ref.watch(activeFilePreviewProvider) != null;
    final narrow = previewOpen ? '文件预览打开时放不下对话详情面板' : '窗口太窄';
    return PanelToggleButton(
      side: PanelSide.right,
      tooltip: switch ((fits, open)) {
        (false, true) => previewOpen ? '$narrow，已隐藏' : '窗口太窄，对话详情面板已隐藏',
        (false, false) => '$narrow，无法显示对话详情面板',
        _ => '对话详情面板',
      },
      onPressed: fits ? () => ref.read(detailPanelProvider.notifier).toggle() : null,
    );
  }
}

class _BotTab extends ConsumerWidget {
  const _BotTab({required this.workspaceId});

  final String workspaceId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final name = ref.watch(
      appStateProvider.select((state) => state.value?.workspaces.where((workspace) => workspace.id == workspaceId).firstOrNull?.name),
    );
    return SessionTitleTab(title: name ?? '新对话');
  }
}

typedef _ConversationSnapshot = ({String? title, String? status, String? model});

// 标题栏按值订阅：DTO 无 ==，3s 轮询换新实例会让整条栏重建
_ConversationSnapshot _conversationSnapshot(AgentsState? data, String conversationId) {
  final record = data?.conversations.where((item) => item.id == conversationId).firstOrNull;
  if (record == null || data == null) return (title: null, status: null, model: null);
  final agent = data.catalog.where((item) => item.id == record.agentId).firstOrNull;
  return (
    title: conversationTitle(record),
    status: record.status,
    model: agent == null || record.kind == acpKind ? null : effectiveModel(record, agent),
  );
}

({ConversationRecord record, CatalogItem? agent, AgentsState data})? _conversationContext(WidgetRef ref, String conversationId) {
  final data = ref.read(appStateProvider).value;
  final record = data?.conversations.where((item) => item.id == conversationId).firstOrNull;
  if (data == null || record == null) return null;
  return (record: record, agent: data.catalog.where((item) => item.id == record.agentId).firstOrNull, data: data);
}

class _ConversationStrip extends ConsumerWidget {
  const _ConversationStrip({required this.conversationId, required this.panelFits});

  final String conversationId;
  final bool panelFits;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final live = ref.watch(
      conversationProvider(conversationId).select((state) => (status: state?.conversation?.status, title: state?.conversation?.title)),
    );
    final snapshot = ref.watch(appStateProvider.select((state) => _conversationSnapshot(state.value, conversationId)));
    return _StripFrame(
      tab: SessionTitleTab(title: _nonEmpty(live.title) ?? snapshot.title ?? '新对话', status: live.status ?? snapshot.status ?? 'idle'),
      actions: [
        if (snapshot.model != null) HeaderPill(label: snapshot.model!, onTap: (anchor) => _pickModel(context, ref, conversationId, anchor)),
        _PanelToggle(fits: panelFits),
        _sessionMenu(
          deleteLabel: '删除对话',
          onRename: () {
            final found = _conversationContext(ref, conversationId);
            if (found != null) renameConversationFlow(context, ref, found.record);
          },
          onDetail: () => _showDetail(context, ref, conversationId),
          onDelete: () => _delete(context, ref, conversationId),
        ),
      ],
    );
  }

  // 菜单返回 null = 取消，'' = 恢复默认；服务端杀进程惰性重建，下条消息生效
  Future<void> _pickModel(BuildContext context, WidgetRef ref, String conversationId, Rect anchor) async {
    final found = _conversationContext(ref, conversationId);
    final agent = found?.agent;
    if (found == null || agent == null) return;
    final selection = await showModelPicker(context, anchor: anchor, agent: agent, current: found.record.model);
    if (selection == null || selection == (found.record.model ?? '')) return;
    if (!context.mounted) return;
    await guardApi(context, () => ref.read(appStateProvider.notifier).configureConversation(conversationId, model: selection));
  }

  void _showDetail(BuildContext context, WidgetRef ref, String conversationId) {
    final found = _conversationContext(ref, conversationId);
    if (found == null) return;
    showConversationDetailDialog(
      context,
      conversation: found.record,
      agent: found.agent,
      workspaceName: found.data.workspaces.where((workspace) => workspace.id == found.record.workspaceId).firstOrNull?.name,
    );
  }

  void _delete(BuildContext context, WidgetRef ref, String conversationId) {
    final found = _conversationContext(ref, conversationId);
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

class _DshStrip extends ConsumerWidget {
  const _DshStrip({required this.sessionId, required this.panelFits});

  final String sessionId;
  final bool panelFits;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final live = ref.watch(
      dshSessionProvider(sessionId).select((state) => (
        status: state?.projection?.running == true ? 'running' : 'idle',
        title: state?.projection?.title,
      )),
    );
    final listedTitle = ref.watch(
      dshSessionsProvider.select((state) => state.value?.sessions.where((session) => session.sessionId == sessionId).firstOrNull?.title),
    );
    final modelRef = ref.watch(dshSessionProvider(sessionId).select((state) => state?.projection?.modelRef));
    final modelLabel = dshModelLabel(ref.watch(dshModelsProvider).value, modelRef);
    return _StripFrame(
      tab: SessionTitleTab(title: _nonEmpty(live.title) ?? _nonEmpty(listedTitle) ?? shortSessionId(sessionId), status: live.status),
      actions: [
        HeaderPill(label: modelLabel, onTap: (anchor) => pickDshModelFlow(context, ref, sessionId, anchor)),
        _PanelToggle(fits: panelFits),
        _sessionMenu(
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
    final listed = ref.read(dshSessionsProvider).value?.sessions.where((session) => session.sessionId == sessionId).firstOrNull;
    return SessionSummary(
      sessionId: sessionId,
      title: _nonEmpty(projection?.title) ?? listed?.title,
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

Widget _sessionMenu({
  required String deleteLabel,
  required VoidCallback onRename,
  required VoidCallback onDetail,
  required VoidCallback onDelete,
}) {
  return PopupMenuButton<String>(
    tooltip: '对话操作',
    iconSize: 18,
    padding: EdgeInsets.zero,
    style: compactMenuButtonStyle,
    onSelected: (action) {
      if (action == 'rename') onRename();
      if (action == 'detail') onDetail();
      if (action == 'delete') onDelete();
    },
    itemBuilder: (context) => [
      const PopupMenuItem(value: 'rename', child: Text('重命名')),
      const PopupMenuItem(value: 'detail', child: Text('详情')),
      PopupMenuItem(value: 'delete', child: Text(deleteLabel)),
    ],
  );
}
