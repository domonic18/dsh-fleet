import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../client/api.dart';
import '../../client/dto_dsh.dart';
import '../../client/dto_mcp.dart';
import '../../state/dsh_state.dart';
import '../../state/skills_state.dart';
import '../agents/anchored_picker.dart';
import '../agents/list_groups.dart';
import '../common/fleet_dialog.dart';
import '../common/settings_kit.dart';

/// 设置页「技能」分区：按 DSH 会话查看技能目录（技能归属会话，由宿主 skills/list 提供）
class SkillSection extends ConsumerStatefulWidget {
  const SkillSection({super.key});

  @override
  ConsumerState<SkillSection> createState() => _SkillSectionState();
}

class _SkillSectionState extends ConsumerState<SkillSection> {
  String? _preferred;

  Future<void> _pickSession(BuildContext context, Rect anchor, List<SessionSummary> sessions, String current) async {
    final choice = await showAnchoredPicker<String>(
      context,
      anchor: anchor,
      title: '会话',
      footnote: null,
      children: [
        for (final session in sessions)
          ListTile(
            dense: true,
            leading: const Icon(Icons.chat_bubble_outline, size: 18),
            title: Text(sessionTitle(session), style: const TextStyle(fontSize: 13), overflow: TextOverflow.ellipsis),
            subtitle: session.cwd == null
                ? null
                : Text(session.cwd!, style: const TextStyle(fontSize: 11), overflow: TextOverflow.ellipsis),
            trailing: session.sessionId == current ? const Icon(Icons.check, size: 16) : null,
            onTap: () => Navigator.of(context).pop(session.sessionId),
          ),
      ],
    );
    if (choice == null || !mounted) return;
    setState(() => _preferred = choice);
  }

  @override
  Widget build(BuildContext context) {
    final sessions = ref.watch(dshStateProvider).value?.sessions ?? const <SessionSummary>[];
    final selected = sessions.byId(_preferred) ?? sessions.firstOrNull;
    return SettingsPageBody(
      title: '技能',
      subtitle: '查看 DSH 会话可用的技能；聊天时在输入区「技能」胶囊里点选即可插入输入框',
      children: [
        const SettingsGroupTitle('会话'),
        if (sessions.isEmpty)
          const SettingsGroupCard(
            children: [SettingsRow(icon: Icons.info_outline, title: '还没有 DSH 会话', subtitle: '技能目录按会话可见，先新建一个 DSH 会话')],
          )
        else
          SettingsGroupCard(
            children: [
              SettingsRow(
                icon: Icons.forum_outlined,
                title: '当前会话',
                value: selected == null ? '—' : sessionTitle(selected),
                onTapAnchor: (anchor) => _pickSession(context, anchor, sessions, selected!.sessionId),
              ),
            ],
          ),
        const SizedBox(height: settingsSectionGap),
        const SettingsGroupTitle('技能目录'),
        selected == null
            ? const SettingsGroupCard(
                children: [SettingsRow(icon: Icons.auto_awesome_outlined, title: '选择会话后查看技能')],
              )
            : _SkillList(sessionId: selected.sessionId),
      ],
    );
  }
}

class _SkillList extends ConsumerWidget {
  const _SkillList({required this.sessionId});

  final String sessionId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final skills = ref.watch(skillsProvider(sessionId));
    return skills.when(
      loading: () => const Padding(
        padding: EdgeInsets.all(24),
        child: Center(child: CircularProgressIndicator()),
      ),
      error: (error, _) => SettingsGroupCard(
        children: [
          SettingsRow(
            icon: Icons.cloud_off,
            title: '技能目录拉取失败',
            subtitle: error is ApiException ? error.message : '$error',
            trailing: TextButton(onPressed: () => ref.invalidate(skillsProvider(sessionId)), child: const Text('重试')),
          ),
        ],
      ),
      data: (list) {
        if (list.isEmpty) {
          return const SettingsGroupCard(
            children: [SettingsRow(icon: Icons.auto_awesome_outlined, title: '该会话没有可用技能')],
          );
        }
        return SettingsGroupCard(
          children: [
            for (final skill in list)
              SettingsRow(
                key: ValueKey('skill-${skill.name}'),
                icon: Icons.auto_awesome_outlined,
                title: '/${skill.name}',
                subtitle: skill.description.isEmpty ? null : skill.description,
                value: skill.modelInvocable ? null : '仅手动',
                onTap: () => showSkillDetailDialog(context, skill),
              ),
          ],
        );
      },
    );
  }
}

Future<void> showSkillDetailDialog(BuildContext context, SkillInfo skill) {
  final scheme = Theme.of(context).colorScheme;
  final labelStyle = TextStyle(fontSize: 12.5, color: scheme.onSurfaceVariant);
  final valueStyle = TextStyle(fontSize: 13, color: scheme.onSurface);
  Widget section(String label, String value) => Padding(
    padding: const EdgeInsets.only(bottom: 10),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label, style: labelStyle),
        const SizedBox(height: 2),
        Text(value, style: valueStyle),
      ],
    ),
  );
  final whenToUse = skill.whenToUse;
  final path = skill.path;
  return showDialog<void>(
    context: context,
    builder: (context) => FleetDialog(
      title: skill.name,
      actions: [DialogPrimaryButton(label: '关闭', onPressed: () => Navigator.of(context).pop())],
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          if (skill.description.isNotEmpty) section('描述', skill.description),
          if (whenToUse != null && whenToUse.isNotEmpty) section('何时使用', whenToUse),
          section('调用方式', skill.modelInvocable ? '模型可自动调用，也可在输入框手动输入 /${skill.name}' : '仅手动输入 /${skill.name} 调用'),
          if (path != null && path.isNotEmpty)
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('路径', style: labelStyle),
                const SizedBox(height: 2),
                SelectableText(
                  path,
                  style: TextStyle(fontFamily: 'monospace', fontSize: 12, color: scheme.onSurfaceVariant),
                ),
              ],
            ),
        ],
      ),
    ),
  );
}
