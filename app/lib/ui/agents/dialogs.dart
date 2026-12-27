import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../client/dto.dart';
import '../../state/app_state.dart';

Future<String?> showAddWorkspaceDialog(BuildContext context, String home) {
  return showDialog<String>(context: context, builder: (context) => _AddWorkspaceDialog(home: home));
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
                        Text(data.path, style: const TextStyle(fontSize: 12, color: Colors.grey)),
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

Future<String?> showRenameDialog(BuildContext context, String initial) async {
  final controller = TextEditingController(text: initial);
  final result = await showDialog<String>(
    context: context,
    builder: (context) => AlertDialog(
      title: const Text('重命名对话'),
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

// 返回 null = 清除模型配置
Future<String?> showModelDialog(BuildContext context, String? current) async {
  final controller = TextEditingController(text: current ?? '');
  final result = await showDialog<String>(
    context: context,
    builder: (context) => AlertDialog(
      title: const Text('设置模型'),
      content: TextField(
        controller: controller,
        autofocus: true,
        decoration: const InputDecoration(labelText: '模型名', helperText: '留空恢复默认'),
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

class CreateConversationRequest {
  const CreateConversationRequest({required this.workspaceId, required this.agentId, this.model});

  final String workspaceId;
  final String agentId;
  final String? model;
}

Future<CreateConversationRequest?> showCreateConversationDialog(
  BuildContext context, {
  required List<WorkspaceRecord> workspaces,
  required List<CatalogItem> catalog,
  required String? initialWorkspaceId,
}) {
  return showDialog<CreateConversationRequest>(
    context: context,
    builder: (context) => _CreateDialog(workspaces: workspaces, catalog: catalog, initialWorkspaceId: initialWorkspaceId),
  );
}

class _CreateDialog extends StatefulWidget {
  const _CreateDialog({
    required this.workspaces,
    required this.catalog,
    required this.initialWorkspaceId,
  });

  final List<WorkspaceRecord> workspaces;
  final List<CatalogItem> catalog;
  final String? initialWorkspaceId;

  @override
  State<_CreateDialog> createState() => _CreateDialogState();
}

class _CreateDialogState extends State<_CreateDialog> {
  late String? _workspaceId = widget.workspaces.any((item) => item.id == widget.initialWorkspaceId)
      ? widget.initialWorkspaceId
      : widget.workspaces.firstOrNull?.id;
  late String? _agentId = widget.catalog.where((item) => item.available).firstOrNull?.id;
  final _modelController = TextEditingController();

  @override
  void dispose() {
    _modelController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (widget.workspaces.isEmpty) {
      return AlertDialog(
        title: const Text('新建对话'),
        content: const Text('请先添加工作区。'),
        actions: [TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('关闭'))],
      );
    }
    return AlertDialog(
      title: const Text('新建对话'),
      content: SizedBox(
        width: 400,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            DropdownButtonFormField<String>(
              initialValue: _workspaceId,
              decoration: const InputDecoration(labelText: '工作区'),
              items: [
                for (final workspace in widget.workspaces)
                  DropdownMenuItem(value: workspace.id, child: Text(workspace.name, overflow: TextOverflow.ellipsis)),
              ],
              onChanged: (value) => setState(() => _workspaceId = value),
            ),
            const SizedBox(height: 12),
            DropdownButtonFormField<String>(
              initialValue: _agentId,
              decoration: const InputDecoration(labelText: 'Agent'),
              items: [
                for (final agent in widget.catalog)
                  DropdownMenuItem(
                    value: agent.id,
                    enabled: agent.available,
                    child: Text(agent.available ? agent.label : '${agent.label}（未检测到 CLI）'),
                  ),
              ],
              onChanged: (value) => setState(() => _agentId = value),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _modelController,
              decoration: const InputDecoration(labelText: '模型（可选，留空用默认）'),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('取消')),
        FilledButton(
          onPressed: _workspaceId == null || _agentId == null
              ? null
              : () => Navigator.of(context).pop(
                  CreateConversationRequest(
                    workspaceId: _workspaceId!,
                    agentId: _agentId!,
                    model: _modelController.text.trim().isEmpty ? null : _modelController.text.trim(),
                  ),
                ),
          child: const Text('创建'),
        ),
      ],
    );
  }
}
