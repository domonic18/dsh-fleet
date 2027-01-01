import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../client/dto_mcp.dart';
import '../../state/skills_state.dart';
import '../agents/anchored_picker.dart';

/// 会话输入区的技能菜单：点选返回技能，调用方负责插入输入框（不自动发送）
Future<SkillInfo?> showDshSkillPicker(BuildContext context, {required Rect anchor, required String sessionId}) {
  return showAnchoredPicker<SkillInfo>(
    context,
    anchor: anchor,
    title: '技能',
    footnote: '点选后插入输入框，不自动发送',
    children: [_SkillOptions(sessionId: sessionId)],
  );
}

// 在光标处插入「/name 」，前后自动补空格；不自动发送，便于继续补充说明
void insertSkillCommand(TextEditingController controller, String name) {
  final value = controller.value;
  final text = value.text;
  final selection = value.selection.isValid ? value.selection : TextSelection.collapsed(offset: text.length);
  final before = text.substring(0, selection.start);
  final after = text.substring(selection.end);
  final prefix = before.isEmpty || before.endsWith(' ') || before.endsWith('\n') ? '' : ' ';
  final suffix = after.startsWith(' ') || after.startsWith('\n') ? '' : ' ';
  final insert = '$prefix/$name$suffix';
  controller.value = TextEditingValue(
    text: '$before$insert$after',
    selection: TextSelection.collapsed(offset: before.length + insert.length),
  );
}

Future<void> pickDshSkillFlow(
  BuildContext context,
  String sessionId,
  Rect anchor,
  TextEditingController controller,
) async {
  final skill = await showDshSkillPicker(context, anchor: anchor, sessionId: sessionId);
  if (skill == null) return;
  insertSkillCommand(controller, skill.name);
}

class _SkillOptions extends ConsumerWidget {
  const _SkillOptions({required this.sessionId});

  final String sessionId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return ref
        .watch(skillsProvider(sessionId))
        .when(
          loading: () => const Padding(
            padding: EdgeInsets.symmetric(vertical: 12),
            child: Center(child: SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2))),
          ),
          error: (_, _) => ListTile(
            dense: true,
            leading: const Icon(Icons.cloud_off, size: 18),
            title: const Text('技能目录拉取失败', style: TextStyle(fontSize: 13)),
            trailing: TextButton(onPressed: () => ref.invalidate(skillsProvider(sessionId)), child: const Text('重试')),
          ),
          data: (list) {
            if (list.isEmpty) {
              return const ListTile(
                dense: true,
                leading: Icon(Icons.auto_awesome_outlined, size: 18),
                title: Text('该会话没有可用技能', style: TextStyle(fontSize: 13)),
              );
            }
            return Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                for (final skill in list)
                  ListTile(
                    dense: true,
                    leading: const Icon(Icons.auto_awesome_outlined, size: 18),
                    title: Text(
                      '/${skill.name}',
                      style: const TextStyle(fontSize: 13, fontFamily: 'monospace'),
                      overflow: TextOverflow.ellipsis,
                    ),
                    subtitle: skill.description.isEmpty
                        ? null
                        : Text(
                            skill.description,
                            style: const TextStyle(fontSize: 11),
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                          ),
                    trailing: skill.modelInvocable ? null : const Text('手动', style: TextStyle(fontSize: 11)),
                    onTap: () => Navigator.of(context).pop(skill),
                  ),
              ],
            );
          },
        );
  }
}
