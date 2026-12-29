import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../client/dto.dart';
import '../../state/app_state.dart';
import '../common/text_field_dialog.dart';
import 'bot_avatar.dart';
import 'bot_avatar_picker.dart';
import 'list_groups.dart';

class CreateBotRequest {
  const CreateBotRequest({required this.path, this.name, this.avatarIcon, this.avatarColor});

  final String path;
  // null/空 = 用目录名
  final String? name;
  // null = 默认头像（smart_toy / 主题色）
  final String? avatarIcon;
  final String? avatarColor;
}

Future<CreateBotRequest?> showCreateBotDialog(BuildContext context, String home) {
  return showDialog<CreateBotRequest>(context: context, builder: (context) => _CreateBotDialog(home: home));
}

Future<bool> _confirm(BuildContext context, {required String title, required String message, required String action}) async {
  final confirmed = await showDialog<bool>(
    context: context,
    builder: (context) => AlertDialog(
      title: Text(title),
      content: Text(message),
      actions: [
        TextButton(onPressed: () => Navigator.of(context).pop(false), child: const Text('取消')),
        FilledButton(onPressed: () => Navigator.of(context).pop(true), child: Text(action)),
      ],
    ),
  );
  return confirmed == true;
}

Future<bool> confirmDeleteConversation(BuildContext context, ConversationRecord conversation) => _confirm(
  context,
  title: '删除对话',
  message: '确定删除「${conversationTitle(conversation)}」？删除后可在提示条里撤销。',
  action: '删除',
);

// 归档是 DSH 会话的删除语义：列表不再显示，撤销窗过期后没有回收站入口，所以同样先确认
Future<bool> confirmArchiveSession(BuildContext context, SessionSummary session) => _confirm(
  context,
  title: '归档会话',
  message: '确定归档「${sessionTitle(session)}」？归档后可在提示条里撤销。',
  action: '归档',
);

Future<bool> confirmRemoveBot(BuildContext context, WorkspaceRecord workspace) async {
  final confirmed = await showDialog<bool>(
    context: context,
    builder: (context) => AlertDialog(
      title: const Text('移除机器人'),
      content: Text('确定移除「${workspace.name}」？该机器人工作区下的对话将一并删除。'),
      actions: [
        TextButton(onPressed: () => Navigator.of(context).pop(false), child: const Text('取消')),
        FilledButton(onPressed: () => Navigator.of(context).pop(true), child: const Text('移除')),
      ],
    ),
  );
  return confirmed == true;
}

class _CreateBotDialog extends ConsumerStatefulWidget {
  const _CreateBotDialog({required this.home});

  final String home;

  @override
  ConsumerState<_CreateBotDialog> createState() => _CreateBotDialogState();
}

class _CreateBotDialogState extends ConsumerState<_CreateBotDialog> {
  late final _nameController = TextEditingController();
  late final _pathController = TextEditingController(text: widget.home);
  late String _browsing = widget.home;
  String? _avatarIcon;
  String? _avatarColor;

  @override
  void dispose() {
    _nameController.dispose();
    _pathController.dispose();
    super.dispose();
  }

  void _navigate(String path) {
    setState(() {
      _browsing = path;
      _pathController.text = path;
    });
  }

  void _submit() {
    final path = _pathController.text.trim();
    if (path.isEmpty) return;
    final name = _nameController.text.trim();
    Navigator.of(context).pop(
      CreateBotRequest(path: path, name: name.isEmpty ? null : name, avatarIcon: _avatarIcon, avatarColor: _avatarColor),
    );
  }

  @override
  Widget build(BuildContext context) {
    final listing = ref.watch(fsListProvider(_browsing));
    return AlertDialog(
      title: const Text('创建机器人'),
      content: SizedBox(
        width: 480,
        height: 500,
        child: Column(
          children: [
            Row(
              children: [
                BotAvatar(iconId: _avatarIcon, colorHex: _avatarColor, size: 44),
                const SizedBox(width: 10),
                Expanded(
                  child: TextField(
                    controller: _nameController,
                    decoration: const InputDecoration(labelText: '机器人名称（可选）', hintText: '默认使用目录名', isDense: true),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            BotAvatarPicker(
              iconId: _avatarIcon,
              colorHex: _avatarColor,
              onIconChanged: (value) => setState(() => _avatarIcon = value),
              onColorChanged: (value) => setState(() => _avatarColor = value),
            ),
            const SizedBox(height: 6),
            TextField(
              controller: _pathController,
              decoration: const InputDecoration(labelText: '工作目录', isDense: true),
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
        FilledButton(onPressed: _submit, child: const Text('创建')),
      ],
    );
  }
}

Future<String?> showRenameDialog(BuildContext context, String initial, {String title = '重命名对话', int? maxLength}) {
  return showDialog<String>(
    context: context,
    builder: (context) => TextFieldDialog(title: title, label: '标题', initial: initial, maxLength: maxLength),
  );
}
