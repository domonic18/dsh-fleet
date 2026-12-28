import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../client/dto.dart';
import '../../state/app_state.dart';
import '../common/guard.dart';
import '../common/widgets.dart';
import 'dialogs.dart';

/// 工作区下拉菜单：锚在上方切换行的弹出层（不走底部弹层），含「全部对话」、工作区管理与添加入口
Future<void> showWorkspaceMenu(
  BuildContext context, {
  required Rect anchor,
  required List<WorkspaceRecord> workspaces,
  required Map<String, int> conversationCounts,
  required String? selectedId,
  required void Function(String? id) onSelect,
  required void Function(String workspaceId) onCreateConversation,
  required VoidCallback onAddWorkspace,
}) {
  final scrim = Theme.of(context).colorScheme.scrim;
  return showGeneralDialog<void>(
    context: context,
    barrierDismissible: true,
    barrierLabel: '关闭工作区菜单',
    barrierColor: scrim.withValues(alpha: 0.24),
    transitionDuration: const Duration(milliseconds: 120),
    pageBuilder: (context, _, _) {
      final theme = Theme.of(context);
      final media = MediaQuery.sizeOf(context);
      final width = anchor.width < 240 ? 240.0 : anchor.width;
      final left = anchor.left.clamp(8.0, (media.width - width - 8).clamp(8.0, double.infinity)).toDouble();
      final maxHeight = (media.height - anchor.bottom - 16).clamp(160.0, 420.0).toDouble();
      return Stack(
        children: [
          Positioned(
            left: left,
            top: anchor.bottom + 4,
            width: width,
            child: Material(
              color: theme.colorScheme.surfaceContainerHigh,
              elevation: 8,
              borderRadius: BorderRadius.circular(12),
              clipBehavior: Clip.antiAlias,
              child: ConstrainedBox(
                constraints: BoxConstraints(maxHeight: maxHeight),
                child: WorkspaceMenu(
                  workspaces: workspaces,
                  conversationCounts: conversationCounts,
                  selectedId: selectedId,
                  onSelect: onSelect,
                  onCreateConversation: onCreateConversation,
                  onAddWorkspace: onAddWorkspace,
                ),
              ),
            ),
          ),
        ],
      );
    },
    transitionBuilder: (context, animation, _, child) => FadeTransition(opacity: animation, child: child),
  );
}

class WorkspaceMenu extends ConsumerStatefulWidget {
  const WorkspaceMenu({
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
  final void Function(String? id) onSelect;
  final void Function(String workspaceId) onCreateConversation;
  final VoidCallback onAddWorkspace;

  @override
  ConsumerState<WorkspaceMenu> createState() => _WorkspaceMenuState();
}

class _WorkspaceMenuState extends ConsumerState<WorkspaceMenu> {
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
    final total = widget.conversationCounts.values.fold<int>(0, (sum, count) => sum + count);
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
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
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
            padding: const EdgeInsets.only(bottom: 6),
            children: [
              ListTile(
                dense: true,
                selected: widget.selectedId == null,
                leading: const Icon(Icons.forum_outlined, size: 18),
                title: Text('全部对话', style: theme.textTheme.bodyMedium?.copyWith(fontSize: 13)),
                trailing: Text('$total', style: mutedStyle),
                onTap: () {
                  _dismiss();
                  widget.onSelect(null);
                },
              ),
              const Divider(height: 8),
              ...rows,
              const Divider(height: 8),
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
    );
  }
}
