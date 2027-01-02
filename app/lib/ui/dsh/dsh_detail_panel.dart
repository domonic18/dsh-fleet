import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../client/dto.dart';
import '../../state/detail_data.dart';
import '../../state/detail_panel.dart';
import '../../state/dsh_state.dart';
import '../agents/agent_icons.dart';
import '../agents/detail/detail_info_tab.dart';
import '../agents/detail/detail_panel_frame.dart';
import '../agents/detail/detail_panel_tabs.dart';
import '../agents/files/file_tree_tab.dart';
import '../agents/list_groups.dart';
import '../agents/session_actions.dart';
import '../common/widgets.dart';
import 'dsh_labels.dart';
import 'dsh_picker_labels.dart';
import 'dsh_pickers.dart';

/// 右侧详情面板的 DSH 会话版：数据取 DshSessionProjection，tab 与对话页一致
class DshDetailPanel extends ConsumerWidget {
  const DshDetailPanel({required this.sessionId, super.key});

  final String sessionId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(dshSessionProvider(sessionId));
    final projection = state?.projection;
    final panel = ref.watch(detailPanelProvider);
    if (projection == null) {
      return Material(child: Center(child: Text(state?.fatal ?? '加载中…')));
    }
    final running = projection.running;
    final data = DetailData.from(projection.entries, conversationRunning: running);
    final workingDirectory = projection.workingDirectory;
    final (:tabs, :active) = buildDetailTabs(data, panel.tab, files: workingDirectory != null);
    final modelCatalog = ref.watch(dshModelsProvider).value;
    final permissionCatalog = ref.watch(dshPermissionsProvider).value;
    final efforts = dshEffortsFor(modelCatalog, projection.modelRef);
    final title = projection.title?.isNotEmpty == true ? projection.title! : shortSessionId(sessionId);
    return DetailPanelFrame(
      icon: AgentIcon.dsh(size: 20, running: running),
      agentLabel: dshAgentLabel,
      renameTooltip: '重命名会话',
      onRename: () => renameSessionFlow(
        context,
        ref,
        SessionSummary(sessionId: sessionId, title: projection.title, cwd: projection.workingDirectory),
      ),
      tabs: tabs,
      activeTab: active,
      onTab: (tab) => ref.read(detailPanelProvider.notifier).selectTab(tab),
      child: switch (active) {
        DetailTab.diff => DiffTab(diffs: data.diffs),
        DetailTab.files => FileTreeTab(
          rootPath: workingDirectory!,
          diffs: data.diffs,
          finishedTools: data.finishedTools,
          running: running,
        ),
        DetailTab.usage => UsageTab(groups: data.groups, total: data.totalUsage!, totalSteps: data.totalSteps),
        DetailTab.todo => TodoTab(todos: data.latestTodo!),
        _ => SessionInfoTab(
          title: title,
          data: data,
          workspaceName: projection.workingDirectory ?? '引擎默认目录',
          model: dshModelLabel(modelCatalog, projection.modelRef),
          permissionMode: dshPermissionLabel(permissionCatalog, projection.permissionPreset),
          effortText: dshEffortLabel(modelCatalog, projection.modelRef),
          statusText: statusLabel(ConversationStatus.ofRunning(running)),
          createdAt: formatDshTime(projection.createdAtMs),
          updatedAt: formatDshTime(projection.updatedAtMs),
          sessionId: sessionId,
          idLabel: '会话 ID',
          actionsEnabled: !running,
          onPickModel: (anchor) => pickDshModelFlow(context, ref, sessionId, anchor),
          onPickEffort: efforts.isEmpty ? null : (anchor) => pickDshEffortFlow(context, ref, sessionId, anchor),
          onPickMode: permissionCatalog == null || permissionCatalog.options.isEmpty
              ? null
              : (anchor) => pickDshPermissionFlow(context, ref, sessionId, anchor),
        ),
      },
    );
  }
}
