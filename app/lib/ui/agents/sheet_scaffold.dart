import 'package:material_ui/material_ui.dart';

// 模型/权限两个选择弹层共用的骨架：标题 + 选项 + 生效说明脚注
class PickerSheet extends StatelessWidget {
  const PickerSheet({required this.title, required this.children, super.key});

  final String title;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
            child: Text(title, style: Theme.of(context).textTheme.titleSmall),
          ),
          ...children,
          const Padding(
            padding: EdgeInsets.fromLTRB(16, 4, 16, 12),
            child: Text('切换后自下一条消息起生效', style: TextStyle(fontSize: 11, color: Colors.grey)),
          ),
        ],
      ),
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
    return ListTile(
      dense: true,
      leading: Icon(icon, size: 18),
      title: const Text('默认', style: TextStyle(fontSize: 13)),
      subtitle: fallback == null ? null : Text('默认（$fallback）', style: const TextStyle(fontSize: 11)),
      trailing: current == null ? const Icon(Icons.check, size: 16) : null,
      onTap: onTap,
    );
  }
}
