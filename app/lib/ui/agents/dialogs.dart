import 'package:material_ui/material_ui.dart';

import '../../client/dto.dart';
import '../common/text_field_dialog.dart';
import 'list/bot_avatar.dart';
import 'list/bot_avatar_picker.dart';
import 'create/directory_picker.dart';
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

Future<CreateBotRequest?> showCreateBotDialog(
  BuildContext context,
  String home, {
  List<String> recentPaths = const [],
  String? deviceId,
  String? deviceName,
}) {
  return showDialog<CreateBotRequest>(
    context: context,
    builder: (context) =>
        _CreateBotDialog(home: home, recentPaths: recentPaths, deviceId: deviceId, deviceName: deviceName),
  );
}

Future<bool> _confirm(
  BuildContext context, {
  required String title,
  required String message,
  required String action,
}) async {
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

Future<bool> confirmDeleteConversation(BuildContext context, ConversationRecord conversation) =>
    _confirm(context, title: '删除对话', message: '确定删除「${conversationTitle(conversation)}」？删除后可在提示条里撤销。', action: '删除');

// 归档是 DSH 会话的删除语义：列表不再显示，撤销窗过期后没有回收站入口，所以同样先确认
Future<bool> confirmArchiveSession(BuildContext context, SessionSummary session) =>
    _confirm(context, title: '归档会话', message: '确定归档「${sessionTitle(session)}」？归档后可在提示条里撤销。', action: '归档');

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

class _CreateBotDialog extends StatefulWidget {
  const _CreateBotDialog({required this.home, this.recentPaths = const [], this.deviceId, this.deviceName});

  final String home;
  final List<String> recentPaths;
  // M5：非空 = 在远程设备上创建，目录选择走远端 fs/list
  final String? deviceId;
  final String? deviceName;

  @override
  State<_CreateBotDialog> createState() => _CreateBotDialogState();
}

class _CreateBotDialogState extends State<_CreateBotDialog> {
  late final _nameController = TextEditingController();
  late final _pathController = TextEditingController(text: widget.home);
  String? _avatarIcon;
  String? _avatarColor;

  @override
  void dispose() {
    _nameController.dispose();
    _pathController.dispose();
    super.dispose();
  }

  Future<void> _pickDirectory() async {
    final picked = await showDirectoryPickerDialog(
      context,
      home: widget.home,
      initialPath: _pathController.text.trim(),
      recentPaths: widget.recentPaths,
      deviceId: widget.deviceId,
      title: widget.deviceName == null ? '选择工作目录' : '选择工作目录 · ${widget.deviceName}',
    );
    if (picked == null || !mounted) return;
    _pathController.value = TextEditingValue(
      text: picked,
      selection: TextSelection.collapsed(offset: picked.length),
    );
  }

  void _submit() {
    final path = _pathController.text.trim();
    if (path.isEmpty) return;
    final name = _nameController.text.trim();
    Navigator.of(context).pop(
      CreateBotRequest(
        path: path,
        name: name.isEmpty ? null : name,
        avatarIcon: _avatarIcon,
        avatarColor: _avatarColor,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('创建机器人'),
      content: SizedBox(
        width: 480,
        child: Column(
          mainAxisSize: MainAxisSize.min,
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
            const SizedBox(height: 12),
            TextField(
              controller: _pathController,
              decoration: InputDecoration(
                labelText: '工作目录',
                hintText: widget.deviceName == null ? '输入路径，或点右侧选择目录' : '输入远端工作目录（${widget.deviceName}）',
                isDense: true,
                suffixIcon: IconButton(
                  tooltip: '选择目录',
                  icon: const Icon(Icons.folder_open_outlined, size: 20),
                  onPressed: _pickDirectory,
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
