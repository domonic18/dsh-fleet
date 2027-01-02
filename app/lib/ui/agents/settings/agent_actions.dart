import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../client/api.dart';
import '../../../client/dto.dart';
import '../../../state/settings_state.dart';
import '../../common/guard.dart';
import '../../common/notices.dart';
import 'agent_edit_dialog.dart';

// directory/save 要求带全量条目字段；空串 = 清除对应默认值
Map<String, dynamic> agentDefaultModelPayload(
  AgentEntry agent,
  String defaultModel, {
  String? defaultEffort,
  String? defaultPermissionMode,
}) {
  final payload = <String, dynamic>{'id': agent.id, 'label': agent.label, 'command': agent.command, 'args': agent.args};
  final models = agent.models;
  if (models != null && models.isNotEmpty) payload['models'] = models;
  final permissionMode = (defaultPermissionMode ?? agent.defaultPermissionMode)?.trim() ?? '';
  if (permissionMode.isNotEmpty) payload['defaultPermissionMode'] = permissionMode;
  final trimmed = defaultModel.trim();
  if (trimmed.isNotEmpty) payload['defaultModel'] = trimmed;
  final effort = (defaultEffort ?? agent.defaultEffort)?.trim() ?? '';
  if (effort.isNotEmpty) payload['defaultEffort'] = effort;
  return payload;
}

// 保存 Agent 新对话默认值；传空串清除对应项，不传保持原值
Future<void> saveAgentDefaults(
  BuildContext context,
  WidgetRef ref,
  AgentEntry agent, {
  String? model,
  String? effort,
  String? mode,
}) async {
  await guardApi(
    context,
    () => ref
        .read(agentDirectoryProvider.notifier)
        .saveAgent(
          agentDefaultModelPayload(
            agent,
            model ?? agent.defaultModel ?? '',
            defaultEffort: effort ?? agent.defaultEffort,
            defaultPermissionMode: mode ?? agent.defaultPermissionMode,
          ),
        ),
  );
}

// 自定义 CLI 路径：directory/save 要全量字段，沿用默认值载荷只换 command
Future<void> saveAgentCommand(BuildContext context, WidgetRef ref, AgentEntry agent, String command) async {
  await guardApi(
    context,
    () => ref.read(agentDirectoryProvider.notifier).saveAgent({
      ...agentDefaultModelPayload(agent, agent.defaultModel ?? ''),
      'command': command,
    }),
  );
}

Future<void> editAgentFlow(BuildContext context, WidgetRef ref, AgentEntry agent) async {
  final payload = await showAgentEditDialog(context, existing: agent);
  if (payload == null || !context.mounted) return;
  await guardApi(context, () => ref.read(agentDirectoryProvider.notifier).saveAgent(payload));
}

// 内置条目的「删除」= 恢复默认；纯自定义条目直接删除。运行中的对话不受影响，空闲进程即时回收
Future<bool> removeAgentFlow(BuildContext context, WidgetRef ref, AgentEntry agent, {required bool builtin}) async {
  final confirmed = await showDialog<bool>(
    context: context,
    builder: (context) => AlertDialog(
      title: Text(builtin ? '恢复默认？' : '删除 Agent？'),
      content: Text(builtin ? '「${agent.label}」将恢复为内置配置。' : '「${agent.label}」将被删除，已有对话保留但不能再发消息给它。'),
      actions: [
        TextButton(onPressed: () => Navigator.of(context).pop(false), child: const Text('取消')),
        FilledButton(
          style: builtin ? null : FilledButton.styleFrom(backgroundColor: Theme.of(context).colorScheme.error),
          onPressed: () => Navigator.of(context).pop(true),
          child: Text(builtin ? '恢复默认' : '删除'),
        ),
      ],
    ),
  );
  if (confirmed != true || !context.mounted) return false;
  try {
    await ref.read(agentDirectoryProvider.notifier).removeAgent(agent.id);
    return true;
  } on ApiException catch (error) {
    if (context.mounted) showNotice(context, error.message);
    return false;
  }
}
