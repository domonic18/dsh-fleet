import 'package:material_ui/material_ui.dart';

import '../common/anchored_menu.dart';

/// 锚定在胶囊下方的选择菜单：标题 + 选项 + 生效说明脚注
Future<T?> showAnchoredPicker<T>(BuildContext context, {required Rect anchor, required String title, required List<Widget> children}) {
  return showAnchoredMenu<T>(
    context,
    anchor: anchor,
    minWidth: 280,
    dismissLabel: '关闭$title选择',
    child: PickerMenu(title: title, children: children),
  );
}

class PickerMenu extends StatelessWidget {
  const PickerMenu({required this.title, required this.children, super.key});

  final String title;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
          child: Align(alignment: Alignment.centerLeft, child: Text(title, style: theme.textTheme.titleSmall)),
        ),
        Flexible(child: ListView(shrinkWrap: true, padding: EdgeInsets.zero, children: children)),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 10),
          child: Text(
            '切换后自下一条消息起生效',
            style: theme.textTheme.labelSmall?.copyWith(color: theme.colorScheme.onSurfaceVariant),
          ),
        ),
      ],
    );
  }
}

// 「默认」选项：点选返回 ''，当前为默认值时打勾；fallback = Agent 默认值，有则注明生效的是它
class DefaultTile extends StatelessWidget {
  const DefaultTile({required this.icon, required this.current, required this.onTap, this.fallback, super.key});

  final IconData icon;
  final String? current;
  final String? fallback;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return ListTile(
      dense: true,
      leading: Icon(icon, size: 18),
      title: Text('默认', style: theme.textTheme.bodyMedium?.copyWith(fontSize: 13)),
      subtitle: fallback == null ? null : Text('默认（$fallback）', style: theme.textTheme.labelSmall),
      trailing: current == null ? Icon(Icons.check, size: 16, color: theme.colorScheme.primary) : null,
      onTap: onTap,
    );
  }
}
