import 'package:material_ui/material_ui.dart';

import '../../../client/dto.dart';
import '../../../state/detail_data.dart';
import '../../common/widgets.dart';
import '../capsules.dart';
import 'detail_rows.dart';
import 'detail_stats.dart';
import '../effort_picker.dart';
import '../list_groups.dart';

/// 信息页：把对话与 Agent 配置折算成通用字段后交给 SessionInfoTab
class InfoTab extends StatelessWidget {
  const InfoTab({
    required this.conversation,
    required this.agent,
    required this.workspaceName,
    this.deviceName,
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
  // M5：非本机对话展示所属设备
  final String? deviceName;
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
      deviceName: deviceName,
      model: model,
      permissionMode: permissionMode,
      effortText: effort == null || effort.isEmpty ? '默认' : effortLabel(effort),
      version: agent?.version,
      statusText: statusLabel(conversation.status),
      createdAt: formatIsoTime(conversation.createdAt),
      updatedAt: formatIsoTime(conversation.updatedAt),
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
    this.deviceName,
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
  // M5：非本机对话展示所属设备
  final String? deviceName;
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
              DetailActionRow(icon: Icons.folder_outlined, label: '机器人', value: workspaceName),
              if (deviceName != null) DetailRow('设备', '$deviceName · SSH'),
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
                DetailActionRow(
                  icon: Icons.settings_outlined,
                  label: 'Agent 设置',
                  value: '',
                  onTap: onOpenAgentSettings,
                ),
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
                DetailCounts(
                  turns: data.turns,
                  tools: data.tools,
                  approvals: data.approvals,
                  questions: data.questions,
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}
