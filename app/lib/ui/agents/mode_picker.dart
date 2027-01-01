import 'package:material_ui/material_ui.dart';

import '../../client/dto.dart';
import 'anchored_picker.dart';

// 权限模式的一句中文说明（自写措辞，不照搬 dsh-Go 文案）
const modeNotes = {
  'default': '每次敏感操作前询问确认',
  'acceptEdits': '自动接受文件编辑，其余操作仍询问',
  'plan': '只读规划，不执行任何修改',
  'bypassPermissions': '跳过全部权限确认，任何操作直接执行',
  'read-only': '只读，不修改任何文件',
  'auto': '自动执行，敏感操作按需确认',
  'full-access': '完全访问：无沙箱、无确认，风险最高',
};

// 高危模式：选择前须二次确认，胶囊与列表项用警示色
const dangerousModes = {'bypassPermissions', 'full-access'};

// 下拉按钮槽（isDense）只有一行高：选中项用 modeLabel，带说明的两行式只放进展开的菜单
Widget modeLabel(String mode, Color error) =>
    Text(mode, style: TextStyle(fontSize: 13, color: dangerousModes.contains(mode) ? error : null));

Widget modeWithNote(String mode, Color error) => Builder(
  builder: (context) => Column(
    mainAxisSize: MainAxisSize.min,
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      modeLabel(mode, error),
      Text(modeNotes[mode] ?? '', style: Theme.of(context).textTheme.labelSmall),
    ],
  ),
);

// 返回 null = 取消，'' = 恢复默认，其余 = 模式 id
Future<String?> showModePicker(
  BuildContext context, {
  required Rect anchor,
  required CatalogItem agent,
  required String? current,
}) {
  return showAnchoredPicker<String>(
    context,
    anchor: anchor,
    title: '权限模式',
    children: [_ModeOptions(agent: agent, current: current)],
  );
}

Future<bool> confirmDangerousMode(BuildContext context, String mode) async {
  final confirmed = await showDialog<bool>(
    context: context,
    builder: (context) => AlertDialog(
      icon: Icon(Icons.warning_amber_rounded, color: Theme.of(context).colorScheme.error),
      title: const Text('启用高风险模式'),
      content: Text('${modeNotes[mode] ?? mode}\n该模式会绕过权限确认，Agent 的操作将无法被拦截，可能造成不可逆的修改。确定启用？'),
      actions: [
        TextButton(onPressed: () => Navigator.of(context).pop(false), child: const Text('取消')),
        FilledButton(
          style: FilledButton.styleFrom(backgroundColor: Theme.of(context).colorScheme.error),
          onPressed: () => Navigator.of(context).pop(true),
          child: const Text('仍要启用'),
        ),
      ],
    ),
  );
  return confirmed == true;
}

class _ModeOptions extends StatelessWidget {
  const _ModeOptions({required this.agent, required this.current});

  final CatalogItem agent;
  final String? current;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final error = theme.colorScheme.error;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        DefaultTile(
          icon: Icons.shield_outlined,
          current: current,
          fallback: agent.defaultPermissionMode,
          onTap: () => Navigator.of(context).pop(''),
        ),
        for (final mode in agent.permissionModes)
          ListTile(
            dense: true,
            leading: Icon(
              dangerousModes.contains(mode) ? Icons.warning_amber_rounded : Icons.shield_outlined,
              size: 18,
              color: dangerousModes.contains(mode) ? error : null,
            ),
            title: Text(
              mode,
              style: theme.textTheme.bodyMedium?.copyWith(
                fontSize: 13,
                color: dangerousModes.contains(mode) ? error : null,
              ),
            ),
            subtitle: Text(modeNotes[mode] ?? '', style: theme.textTheme.labelSmall),
            trailing: current == mode ? Icon(Icons.check, size: 16, color: theme.colorScheme.primary) : null,
            onTap: () async {
              if (dangerousModes.contains(mode) && mode != current) {
                final confirmed = await confirmDangerousMode(context, mode);
                if (!confirmed || !context.mounted) return;
              }
              if (context.mounted) Navigator.of(context).pop(mode);
            },
          ),
      ],
    );
  }
}
