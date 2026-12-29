import 'package:material_ui/material_ui.dart';

import '../../client/dto.dart';
import 'anchored_picker.dart';

// 思考深度中文标签（自写措辞）；DSH 目录项自带 name 时优先用它
const effortNotes = {
  'off': '关闭',
  'none': '关闭',
  'minimal': '极低',
  'low': '低',
  'medium': '中',
  'high': '高',
  'xhigh': '极高',
  'max': '最高',
};

String effortLabel(String id, [String? name]) => name != null && name.isNotEmpty ? name : (effortNotes[id] ?? id);

String effectiveEffortLabel(ConversationRecord conversation, CatalogItem agent) {
  final effort = conversation.effort ?? agent.defaultEffort;
  return effort == null || effort.isEmpty ? '默认' : effortLabel(effort);
}

// 返回 null = 取消，'' = 恢复默认，其余 = 思考深度 id
Future<String?> showEffortPicker(
  BuildContext context, {
  required Rect anchor,
  required CatalogItem agent,
  required String? current,
}) {
  return showAnchoredPicker<String>(
    context,
    anchor: anchor,
    title: '思考深度',
    children: [_EffortOptions(agent: agent, current: current)],
  );
}

class _EffortOptions extends StatelessWidget {
  const _EffortOptions({required this.agent, required this.current});

  final CatalogItem agent;
  final String? current;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        DefaultTile(
          icon: Icons.psychology_outlined,
          current: current,
          fallback: agent.defaultEffort == null ? null : effortLabel(agent.defaultEffort!),
          onTap: () => Navigator.of(context).pop(''),
        ),
        for (final effort in agent.efforts)
          ListTile(
            dense: true,
            leading: const Icon(Icons.psychology_outlined, size: 18),
            title: Text(effortLabel(effort), style: theme.textTheme.bodyMedium?.copyWith(fontSize: 13)),
            subtitle: Text(effort, style: theme.textTheme.labelSmall),
            trailing: current == effort ? Icon(Icons.check, size: 16, color: theme.colorScheme.primary) : null,
            onTap: () => Navigator.of(context).pop(effort),
          ),
      ],
    );
  }
}
