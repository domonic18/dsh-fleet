import 'package:material_ui/material_ui.dart';

import '../../client/dto.dart';
import '../../client/turn_usage.dart';
import '../../state/detail_data.dart';
import '../../state/detail_panel.dart';
import '../../state/diff_lines.dart';
import '../../state/timeline.dart';
import '../../state/todo_list.dart';
import '../../state/turn_groups.dart';
import '../common/widgets.dart';
import '../theme/status_colors.dart';
import 'capsules.dart';
import 'detail_panel_frame.dart';
import 'detail_rows.dart';
import 'detail_stats.dart';
import 'diff_card.dart';
import 'effort_picker.dart';
import 'todo_card.dart';

/// 详情面板可用 tab 与回落后的当前 tab（无对应数据的 tab 隐藏并回落到信息页）
({List<DetailPanelTab> tabs, String active}) buildDetailTabs(DetailData data, String requested) {
  final available = [
    detailTabInfo,
    if (data.latestTodo != null) detailTabTodo,
    detailTabDiff,
    if (data.hasUsage) detailTabUsage,
  ];
  return (
    tabs: [
      const DetailPanelTab(id: detailTabInfo, label: '信息', icon: Icons.info_outline),
      if (data.latestTodo != null) const DetailPanelTab(id: detailTabTodo, label: '进度', icon: Icons.checklist_rounded),
      DetailPanelTab(id: detailTabDiff, label: '改动 ${data.diffs.length}', icon: Icons.difference_outlined),
      if (data.hasUsage) const DetailPanelTab(id: detailTabUsage, label: '用量', icon: Icons.bar_chart_rounded),
    ],
    active: available.contains(requested) ? requested : detailTabInfo,
  );
}

/// 信息页：把对话与 Agent 配置折算成通用字段后交给 SessionInfoTab
class InfoTab extends StatelessWidget {
  const InfoTab({
    required this.conversation,
    required this.agent,
    required this.workspaceName,
    required this.data,
    this.actionsEnabled = true,
    this.onPickModel,
    this.onPickMode,
    this.onPickEffort,
    this.onOpenAgentSettings,
    super.key,
  });

  final ConversationRecord conversation;
  final CatalogItem? agent;
  final String? workspaceName;
  final DetailData data;
  // 运行中不可改配置：行仍显示但不可点
  final bool actionsEnabled;
  // 为空表示该行不可点（ACP 不消费模型、无权限模式/无思考深度时隐藏整行）
  final void Function(Rect anchor)? onPickModel;
  final void Function(Rect anchor)? onPickMode;
  final void Function(Rect anchor)? onPickEffort;
  final void Function(Rect anchor)? onOpenAgentSettings;

  @override
  Widget build(BuildContext context) {
    final model = effectiveModel(conversation, agent);
    final permissionMode = conversation.permissionMode ?? agent?.defaultPermissionMode ?? '默认';
    final effort = conversation.effort ?? agent?.defaultEffort;
    return SessionInfoTab(
      title: conversation.title.isEmpty ? '新对话' : conversation.title,
      data: data,
      workspaceName: workspaceName ?? conversation.workspaceId,
      model: model,
      permissionMode: permissionMode,
      effortText: effort == null || effort.isEmpty ? '默认' : effortLabel(effort),
      version: agent?.version,
      statusText: statusLabel(conversation.status),
      createdAt: conversation.createdAt,
      updatedAt: conversation.updatedAt,
      sessionId: conversation.id,
      idLabel: '对话 ID',
      actionsEnabled: actionsEnabled,
      onPickModel: onPickModel,
      onPickEffort: onPickEffort,
      onPickMode: onPickMode,
      onOpenAgentSettings: onOpenAgentSettings,
    );
  }
}

/// 信息页通用内容（仿 dsh-Go）：标题 + 共 N 轮 → 统计卡 → 可点行 → 次要信息卡；对话与 DSH 会话共用
class SessionInfoTab extends StatelessWidget {
  const SessionInfoTab({
    required this.title,
    required this.data,
    required this.workspaceName,
    required this.model,
    required this.permissionMode,
    required this.effortText,
    required this.statusText,
    required this.createdAt,
    required this.updatedAt,
    required this.sessionId,
    required this.idLabel,
    this.version,
    this.actionsEnabled = true,
    this.onPickModel,
    this.onPickEffort,
    this.onPickMode,
    this.onOpenAgentSettings,
    super.key,
  });

  final String title;
  final DetailData data;
  final String workspaceName;
  final String model;
  final String permissionMode;
  final String effortText;
  final String statusText;
  final String createdAt;
  final String updatedAt;
  final String sessionId;
  final String idLabel;
  // 服务端探测的 Agent CLI 版本；缺失（自定义 / ACP / 探测失败）不显示该行
  final String? version;
  final bool actionsEnabled;
  final void Function(Rect anchor)? onPickModel;
  final void Function(Rect anchor)? onPickEffort;
  final void Function(Rect anchor)? onPickMode;
  final void Function(Rect anchor)? onOpenAgentSettings;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final muted = theme.textTheme.labelSmall?.copyWith(color: theme.colorScheme.onSurfaceVariant);
    return ListView(
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 16),
      children: [
        Text(
          title,
          style: theme.textTheme.titleMedium?.copyWith(fontSize: 16, fontWeight: FontWeight.w600),
          overflow: TextOverflow.ellipsis,
        ),
        const SizedBox(height: 2),
        Text('共 ${data.turns} 轮', style: muted),
        const SizedBox(height: 10),
        DetailStatsCard(data: data),
        const SizedBox(height: 10),
        Card(
          margin: EdgeInsets.zero,
          child: Column(
            children: [
              DetailActionRow(icon: Icons.folder_outlined, label: '工作区', value: workspaceName),
              if (onPickModel != null)
                DetailActionRow(
                  icon: Icons.memory_outlined,
                  label: '模型',
                  value: model,
                  onTap: actionsEnabled ? onPickModel : null,
                ),
              if (onPickEffort != null)
                DetailActionRow(
                  icon: Icons.psychology_outlined,
                  label: '思考深度',
                  value: effortText,
                  onTap: actionsEnabled ? onPickEffort : null,
                ),
              if (onPickMode != null)
                DetailActionRow(
                  icon: Icons.shield_outlined,
                  label: '权限模式',
                  value: permissionMode,
                  onTap: actionsEnabled ? onPickMode : null,
                ),
              if (onOpenAgentSettings != null)
                DetailActionRow(icon: Icons.settings_outlined, label: 'Agent 设置', value: '', onTap: onOpenAgentSettings),
            ],
          ),
        ),
        const SizedBox(height: 10),
        Card(
          margin: EdgeInsets.zero,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(14, 10, 14, 10),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                DetailRow('状态', statusText),
                DetailRow('创建时间', createdAt),
                DetailRow('更新时间', updatedAt),
                if (version != null && version!.isNotEmpty) DetailRow('版本', version!),
                DetailRow(idLabel, sessionId, selectable: true),
                const Divider(height: 16),
                DetailCounts(turns: data.turns, tools: data.tools, approvals: data.approvals, questions: data.questions),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

class DiffTab extends StatelessWidget {
  const DiffTab({required this.diffs, super.key});

  final List<DiffInfo> diffs;

  @override
  Widget build(BuildContext context) {
    if (diffs.isEmpty) {
      return const EmptyView('暂无改动', icon: Icons.difference_outlined);
    }
    return ListView.builder(
      padding: const EdgeInsets.all(8),
      itemCount: diffs.length,
      itemBuilder: (context, index) => _DiffRow(diffs[index]),
    );
  }
}

class _DiffRow extends StatelessWidget {
  const _DiffRow(this.diff);

  final DiffInfo diff;

  @override
  Widget build(BuildContext context) {
    final result = computeDiff(diff.oldText, diff.newText);
    return InkWell(
      borderRadius: BorderRadius.circular(8),
      onTap: () => showDialog<void>(
        context: context,
        builder: (context) => AlertDialog(
          title: Text(diff.path, style: const TextStyle(fontFamily: 'monospace', fontSize: 14)),
          content: SizedBox(
            width: 640,
            child: SingleChildScrollView(child: DiffCard(diff, initiallyExpanded: true)),
          ),
          actions: [TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('关闭'))],
        ),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 8),
        child: Row(
          children: [
            const Icon(Icons.difference_outlined, size: 16),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                diff.path,
                style: const TextStyle(fontFamily: 'monospace', fontSize: 12.5),
                overflow: TextOverflow.ellipsis,
              ),
            ),
            Text(
              '+${result.added}',
              style: TextStyle(fontSize: 12, fontFamily: 'monospace', color: AppStatusColors.of(context).ok),
            ),
            const SizedBox(width: 6),
            Text(
              '−${result.removed}',
              style: TextStyle(fontSize: 12, fontFamily: 'monospace', color: Theme.of(context).colorScheme.error),
            ),
          ],
        ),
      ),
    );
  }
}

class UsageTab extends StatelessWidget {
  const UsageTab({required this.groups, required this.total, required this.totalSteps, super.key});

  final List<TurnGroup> groups;
  final TurnUsage total;
  final int totalSteps;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final muted = theme.textTheme.labelSmall?.copyWith(color: theme.colorScheme.onSurfaceVariant);
    return ListView(
      padding: const EdgeInsets.all(12),
      children: [
        for (var i = 0; i < groups.length; i++)
          if (groups[i].usage case final usage?)
            Tooltip(
              message: usage.describe(),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 6),
                child: Row(
                  children: [
                    Expanded(child: Text('第 ${i + 1} 回合', style: theme.textTheme.bodySmall)),
                    Text(usage.formatSummary(groups[i].toolCount), style: muted),
                  ],
                ),
              ),
            ),
        const Divider(height: 17),
        Tooltip(
          message: total.describe(),
          child: Row(
            children: [
              Expanded(child: Text('合计', style: theme.textTheme.bodySmall?.copyWith(fontWeight: FontWeight.w600))),
              Text(total.formatSummary(totalSteps), style: muted),
            ],
          ),
        ),
      ],
    );
  }
}

class TodoTab extends StatelessWidget {
  const TodoTab({required this.todos, super.key});

  final List<TodoItem> todos;

  @override
  Widget build(BuildContext context) {
    return ListView(padding: const EdgeInsets.all(12), children: [TodoCard(todos)]);
  }
}
