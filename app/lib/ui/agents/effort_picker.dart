import 'package:material_ui/material_ui.dart';

import '../../client/dto.dart';
import '../common/segmented_pill.dart';
import 'effort_slider.dart';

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
  String? subtitle,
  String? defaultNote,
}) {
  final fallback = agent.defaultEffort;
  return showEffortSlider(
    context,
    anchor: anchor,
    levels: [for (final effort in agent.efforts) EffortLevel(effort, effortLabel(effort))],
    current: current,
    subtitle: subtitle ?? agent.label,
    defaultNote:
        defaultNote ??
        (fallback == null || fallback.isEmpty ? '沿用 Agent 默认思考深度' : '沿用 Agent 默认（${effortLabel(fallback)}）'),
  );
}

/// 思考深度分段胶囊选项（弹层/菜单共用）：默认 + 各档位，点选即关闭菜单返回所选 id
class EffortPillOptions extends StatelessWidget {
  const EffortPillOptions({required this.segments, required this.selected, super.key});

  final List<PillSegment<String>> segments;
  final String? selected;

  @override
  Widget build(BuildContext context) {
    final active = segments.any((segment) => segment.value == selected) ? selected! : '';
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
      child: SegmentedPill<String>(
        height: 40,
        segments: segments,
        selected: active,
        onChanged: (value) => Navigator.of(context).pop(value),
      ),
    );
  }
}
