import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../client/dto.dart';
import '../../state/app_state.dart';
import '../common/guard.dart';
import '../common/widgets.dart';
import '../shell/sidebar_frame.dart';
import 'dialogs.dart';

const double _workspaceListMaxHeight = 220;

/// 侧栏常驻工作区区：可折叠头（标题 + 数量 + 添加/折叠）+「全部对话」行 + 工作区行（置顶/分组/对话数 + 行菜单）
class WorkspaceSection extends ConsumerStatefulWidget {
  const WorkspaceSection({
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
  ConsumerState<WorkspaceSection> createState() => _WorkspaceSectionState();
}

class _WorkspaceSectionState extends ConsumerState<WorkspaceSection> {
  bool _collapsed = false;

  Future<void> _rename(WorkspaceRecord workspace) async {
    final name = await showRenameDialog(context, workspace.name, title: '重命名工作区');
    if (name == null || name.isEmpty || name == workspace.name) return;
    if (!mounted) return;
    await guardApi(context, () => ref.read(appStateProvider.notifier).updateWorkspace(workspace.id, name: name));
  }

  Future<void> _togglePin(WorkspaceRecord workspace) async {
    await guardApi(
      context,
      () => ref.read(appStateProvider.notifier).updateWorkspace(workspace.id, pinned: workspace.pinned != true),
    );
  }

  Future<void> _setGroup(WorkspaceRecord workspace) async {
    final groups = widget.workspaces.map((item) => item.group).whereType<String>().toSet();
    final group = await showGroupDialog(context, groups: groups, current: workspace.group);
    if (group == null || group == (workspace.group ?? '')) return;
    if (!mounted) return;
    await guardApi(context, () => ref.read(appStateProvider.notifier).updateWorkspace(workspace.id, group: group));
  }

  Future<void> _remove(WorkspaceRecord workspace) async {
    final confirmed = await confirmRemoveWorkspace(context, workspace);
    if (!confirmed) return;
    if (!mounted) return;
    await guardApi(context, () => ref.read(appStateProvider.notifier).removeWorkspace(workspace.id));
  }

  Widget _header(BuildContext context, ThemeData theme, WorkspaceRecord? current) {
    final scheme = theme.colorScheme;
    final mutedStyle = theme.textTheme.labelSmall?.copyWith(color: scheme.onSurfaceVariant);
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 6, 8, 0),
      child: Row(
        children: [
          Expanded(
            child: Text(
              _collapsed ? (current?.name ?? '全部对话') : '工作区',
              style: theme.textTheme.bodySmall?.copyWith(fontSize: 12.5, fontWeight: FontWeight.w600, color: scheme.onSurface),
              overflow: TextOverflow.ellipsis,
            ),
          ),
          if (!_collapsed) Text('${widget.workspaces.length} 个', style: mutedStyle),
          SidebarIconButton(icon: Icons.add_rounded, tooltip: '添加工作区', onPressed: widget.onAddWorkspace),
          SidebarIconButton(
            icon: _collapsed ? Icons.expand_more_rounded : Icons.expand_less_rounded,
            tooltip: _collapsed ? '展开工作区' : '折叠工作区',
            onPressed: () => setState(() => _collapsed = !_collapsed),
          ),
        ],
      ),
    );
  }

  Widget _allTile(BuildContext context, ThemeData theme) {
    final mutedStyle = theme.textTheme.labelSmall?.copyWith(color: theme.colorScheme.onSurfaceVariant);
    final total = widget.conversationCounts.values.fold<int>(0, (sum, count) => sum + count);
    return ListTile(
      dense: true,
      contentPadding: const EdgeInsets.symmetric(horizontal: 10),
      selected: widget.selectedId == null,
      leading: const Icon(Icons.forum_outlined, size: 18),
      title: Text('全部对话', style: theme.textTheme.bodyMedium?.copyWith(fontSize: 13)),
      trailing: Text('$total', style: mutedStyle),
      onTap: () => widget.onSelect(null),
    );
  }

  Widget _workspaceTile(WorkspaceRecord workspace, ThemeData theme) {
    final mutedStyle = theme.textTheme.labelSmall?.copyWith(color: theme.colorScheme.onSurfaceVariant);
    return ListTile(
      dense: true,
      contentPadding: const EdgeInsets.symmetric(horizontal: 10),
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
              if (action == 'new-conversation') widget.onCreateConversation(workspace.id);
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
      onTap: () => widget.onSelect(workspace.id),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final current = widget.workspaces.where((workspace) => workspace.id == widget.selectedId).firstOrNull;
    // server 已按 置顶→分组→其余 排好，组名变化处插分组头
    final rows = <Widget>[_allTile(context, theme)];
    String? lastGroup;
    for (final workspace in widget.workspaces) {
      final group = workspace.pinned == true ? null : workspace.group;
      if (group != null && group != lastGroup) rows.add(SectionLabel(group));
      lastGroup = group;
      rows.add(_workspaceTile(workspace, theme));
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        _header(context, theme, current),
        if (!_collapsed)
          ConstrainedBox(
            constraints: const BoxConstraints(maxHeight: _workspaceListMaxHeight),
            child: ListView(shrinkWrap: true, padding: const EdgeInsets.only(bottom: 4), children: rows),
          ),
      ],
    );
  }
}
