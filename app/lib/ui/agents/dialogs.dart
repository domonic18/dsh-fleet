import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../client/dto.dart';
import '../../state/app_state.dart';
import 'list_groups.dart';

Future<String?> showAddWorkspaceDialog(BuildContext context, String home) {
  return showDialog<String>(context: context, builder: (context) => _AddWorkspaceDialog(home: home));
}

Future<bool> confirmDeleteConversation(BuildContext context, ConversationRecord conversation) async {
  final confirmed = await showDialog<bool>(
    context: context,
    builder: (context) => AlertDialog(
      title: const Text('删除对话'),
      content: Text('确定删除「${conversationTitle(conversation)}」？删除后可在提示条里撤销。'),
      actions: [
        TextButton(onPressed: () => Navigator.of(context).pop(false), child: const Text('取消')),
        FilledButton(onPressed: () => Navigator.of(context).pop(true), child: const Text('删除')),
      ],
    ),
  );
  return confirmed == true;
}

Future<bool> confirmRemoveWorkspace(BuildContext context, WorkspaceRecord workspace) async {
  final confirmed = await showDialog<bool>(
    context: context,
    builder: (context) => AlertDialog(
      title: const Text('移除工作区'),
      content: Text('确定移除「${workspace.name}」？该工作区下的对话将一并删除。'),
      actions: [
        TextButton(onPressed: () => Navigator.of(context).pop(false), child: const Text('取消')),
        FilledButton(onPressed: () => Navigator.of(context).pop(true), child: const Text('移除')),
      ],
    ),
  );
  return confirmed == true;
}

class _AddWorkspaceDialog extends ConsumerStatefulWidget {
  const _AddWorkspaceDialog({required this.home});

  final String home;

  @override
  ConsumerState<_AddWorkspaceDialog> createState() => _AddWorkspaceDialogState();
}

class _AddWorkspaceDialogState extends ConsumerState<_AddWorkspaceDialog> {
  late final _pathController = TextEditingController(text: widget.home);
  String _browsing = '';

  @override
  void dispose() {
    _pathController.dispose();
    super.dispose();
  }

  void _navigate(String path) {
    setState(() {
      _browsing = path;
      _pathController.text = path;
    });
  }

  @override
  Widget build(BuildContext context) {
    final listing = ref.watch(fsListProvider(_browsing));
    return AlertDialog(
      title: const Text('添加工作区'),
      content: SizedBox(
        width: 480,
        height: 420,
        child: Column(
          children: [
            TextField(
              controller: _pathController,
              decoration: const InputDecoration(labelText: '绝对路径', isDense: true),
            ),
            const SizedBox(height: 8),
            Expanded(
              child: listing.when(
                loading: () => const Center(child: CircularProgressIndicator()),
                error: (error, _) => Center(child: Text('目录读取失败：$error')),
                data: (data) => Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Text(
                          data.path,
                          style: Theme.of(context).textTheme.labelSmall?.copyWith(color: Theme.of(context).colorScheme.onSurfaceVariant),
                        ),
                        const Spacer(),
                        if (data.parent != null)
                          TextButton.icon(
                            onPressed: () => _navigate(data.parent!),
                            icon: const Icon(Icons.arrow_upward, size: 16),
                            label: const Text('上级'),
                          ),
                      ],
                    ),
                    Expanded(
                      child: ListView(
                        children: [
                          for (final dir in data.dirs)
                          ListTile(
                            dense: true,
                            leading: const Icon(Icons.folder_outlined, size: 18),
                            title: Text(dir.name, style: const TextStyle(fontSize: 13)),
                            onTap: () => _navigate(dir.path),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('取消')),
        FilledButton(
          onPressed: () => Navigator.of(context).pop(_pathController.text.trim()),
          child: const Text('添加'),
        ),
      ],
    );
  }
}

Future<String?> showRenameDialog(BuildContext context, String initial, {String title = '重命名对话'}) async {
  final controller = TextEditingController(text: initial);
  final result = await showDialog<String>(
    context: context,
    builder: (context) => AlertDialog(
      title: Text(title),
      content: TextField(
        controller: controller,
        autofocus: true,
        decoration: const InputDecoration(labelText: '标题'),
        onSubmitted: (value) => Navigator.of(context).pop(value.trim()),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('取消')),
        FilledButton(
          onPressed: () => Navigator.of(context).pop(controller.text.trim()),
          child: const Text('保存'),
        ),
      ],
    ),
  );
  controller.dispose();
  return result;
}

// 返回 null = 取消，'' = 清除分组，其余 = 设为该分组（新建走顶部输入框）
Future<String?> showGroupDialog(BuildContext context, {required Set<String> groups, String? current}) async {
  final controller = TextEditingController();
  final result = await showDialog<String>(
    context: context,
    builder: (context) => AlertDialog(
      title: const Text('设置分组'),
      content: SizedBox(
        width: 320,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: controller,
              autofocus: true,
              decoration: const InputDecoration(labelText: '新分组名', helperText: '最多 24 字符'),
              onSubmitted: (value) => Navigator.of(context).pop(value.trim()),
            ),
            const SizedBox(height: 8),
            Flexible(
              child: ListView(
                shrinkWrap: true,
                children: [
                  ListTile(
                    dense: true,
                    leading: const Icon(Icons.folder_off_outlined, size: 18),
                    title: const Text('无分组', style: TextStyle(fontSize: 13)),
                    trailing: current == null ? const Icon(Icons.check, size: 16) : null,
                    onTap: () => Navigator.of(context).pop(''),
                  ),
                  for (final group in groups)
                    ListTile(
                      dense: true,
                      leading: const Icon(Icons.folder_outlined, size: 18),
                      title: Text(group, style: const TextStyle(fontSize: 13)),
                      trailing: group == current ? const Icon(Icons.check, size: 16) : null,
                      onTap: () => Navigator.of(context).pop(group),
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('取消')),
        FilledButton(
          onPressed: () => Navigator.of(context).pop(controller.text.trim()),
          child: const Text('保存'),
        ),
      ],
    ),
  );
  controller.dispose();
  return result;
}
