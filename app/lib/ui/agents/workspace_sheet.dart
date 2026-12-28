import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../client/dto.dart';
import '../../state/app_state.dart';
import '../common/guard.dart';
import '../common/widgets.dart';
import 'dialogs.dart';

/// 工作区切换弹层：选择工作区、管理（重命名/置顶/分组/移除）与添加入口
Future<void> showWorkspaceSheet(
  BuildContext context, {
  required List<WorkspaceRecord> workspaces,
  required Map<String, int> conversationCounts,
  required String? selectedId,
  required void Function(String id) onSelect,
  required void Function(String workspaceId) onCreateConversation,
  required VoidCallback onAddWorkspace,
}) {
  return showModalBottomSheet<void>(
    context: context,
    builder: (context) => WorkspaceSheet(
      workspaces: workspaces,
      conversationCounts: conversationCounts,
      selectedId: selectedId,
      onSelect: onSelect,
      onCreateConversation: onCreateConversation,
      onAddWorkspace: onAddWorkspace,
    ),
  );
}

class WorkspaceSheet extends ConsumerStatefulWidget {
  const WorkspaceSheet({
    required this.workspaces,
    required this.conversationCounts,
    required this.selectedId,
    required this.onSelect,
    required this.onCreateConversation,
    required this.onAddWorkspace,
    super.key,
  });

  final List<WorkspaceRecord> workspaces;
  final Map<String, int> conversationCounts;
  final String? selectedId;
  final void Function(String id) onSelect;
  final void Function(String workspaceId) onCreateConversation;
  final VoidCallback onAddWorkspace;

  @override
  ConsumerState<WorkspaceSheet> createState() => _WorkspaceSheetState();
}

class _WorkspaceSheetState extends ConsumerState<WorkspaceSheet> {
  void _dismiss() {
    if (mounted) Navigator.of(context).pop();
  }

  Future<void> _rename(WorkspaceRecord workspace) async {
    final name = await showRenameDialog(context, workspace.name, title: '重命名工作区');
    if (name == null || name.isEmpty || name == workspace.name) return;
    if (!mounted) return;
    await guardApi(context, () => ref.read(appStateProvider.notifier).updateWorkspace(workspace.id, name: name));
    _dismiss();
  }

  Future<void> _togglePin(WorkspaceRecord workspace) async {
    await guardApi(
      context,
      () => ref.read(appStateProvider.notifier).updateWorkspace(workspace.id, pinned: workspace.pinned != true),
    );
    _dismiss();
  }

  Future<void> _setGroup(WorkspaceRecord workspace) async {
    final groups = widget.workspaces.map((item) => item.group).whereType<String>().toSet();
    final group = await showGroupDialog(context, groups: groups, current: workspace.group);
    if (group == null || group == (workspace.group ?? '')) return;
    if (!mounted) return;
    await guardApi(context, () => ref.read(appStateProvider.notifier).updateWorkspace(workspace.id, group: group));
    _dismiss();
  }

  Future<void> _remove(WorkspaceRecord workspace) async {
    final confirmed = await confirmRemoveWorkspace(context, workspace);
    if (!confirmed) return;
    if (!mounted) return;
    await guardApi(context, () => ref.read(appStateProvider.notifier).removeWorkspace(workspace.id));
    _dismiss();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final mutedStyle = theme.textTheme.labelSmall?.copyWith(color: scheme.onSurfaceVariant);
    String? lastGroup;
    final rows = <Widget>[];
    for (final workspace in widget.workspaces) {
      // server 已按 置顶→分组→其余 排好，组名变化处插分组头
      final group = workspace.pinned == true ? null : workspace.group;
      if (group != null && group != lastGroup) {
        rows.add(SectionLabel(group));
      }
      lastGroup = group;
      rows.add(
        ListTile(
          dense: true,
          selected: workspace.id == widget.selectedId,
          leading: Icon(workspace.pinned == true ? Icons.push_pin_outlined : Icons.folder_outlined, size: 18),
          title: Text(workspace.name, style: theme.textTheme.bodyMedium?.copyWith(fontSize: 13), overflow: TextOverflow.ellipsis),
          trailing: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text('${widget.conversationCounts[workspace.id] ?? 0}', style: mutedStyle),
              PopupMenuButton<String>(
                tooltip: '工作区操作',
                iconSize: 16,
                padding: EdgeInsets.zero,
                onSelected: (action) {
                  if (action == 'new-conversation') {
                    _dismiss();
                    widget.onCreateConversation(workspace.id);
                  }
                  if (action == 'rename') _rename(workspace);
                  if (action == 'pin') _togglePin(workspace);
                  if (action == 'group') _setGroup(workspace);
                  if (action == 'remove') _remove(workspace);
                },
                itemBuilder: (context) => [
                  const PopupMenuItem(value: 'new-conversation', child: Text('在此新建对话')),
                  const PopupMenuItem(value: 'rename', child: Text('重命名')),
                  PopupMenuItem(value: 'pin', child: Text(workspace.pinned == true ? '取消置顶' : '置顶')),
                  const PopupMenuItem(value: 'group', child: Text('分组…')),
                  const PopupMenuItem(value: 'remove', child: Text('移除工作区')),
                ],
              ),
            ],
          ),
          onTap: () {
            _dismiss();
            widget.onSelect(workspace.id);
          },
        ),
      );
    }
    return SafeArea(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 14, 16, 4),
            child: Row(
              children: [
                Expanded(child: Text('工作区', style: theme.textTheme.titleSmall)),
                Text('${widget.workspaces.length} 个', style: mutedStyle),
              ],
            ),
          ),
          Flexible(
            child: ListView(
              shrinkWrap: true,
              padding: const EdgeInsets.only(bottom: 8),
              children: [
                ...rows,
                ListTile(
                  dense: true,
                  leading: const Icon(Icons.add, size: 18),
                  title: Text('添加工作区', style: theme.textTheme.bodyMedium?.copyWith(fontSize: 13)),
                  onTap: () {
                    _dismiss();
                    widget.onAddWorkspace();
                  },
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
