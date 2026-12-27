import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../client/dto.dart';
import '../../state/app_state.dart';
import '../common/guard.dart';
import '../common/widgets.dart';
import 'conversation_view.dart';
import 'dialogs.dart';

class AgentsPage extends ConsumerStatefulWidget {
  const AgentsPage({super.key});

  @override
  ConsumerState<AgentsPage> createState() => _AgentsPageState();
}

class _AgentsPageState extends ConsumerState<AgentsPage> {
  String? _workspaceId;
  String? _conversationId;

  Future<void> _addWorkspace() async {
    final home = ref.read(appStateProvider).value?.home ?? '/';
    final path = await showAddWorkspaceDialog(context, home);
    if (path == null || path.isEmpty) return;
    if (!mounted) return;
    await guardApi(context, () => ref.read(appStateProvider.notifier).addWorkspace(path));
  }

  Future<void> _removeWorkspace(WorkspaceRecord workspace) async {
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
    if (confirmed != true) return;
    if (!mounted) return;
    await guardApi(context, () => ref.read(appStateProvider.notifier).removeWorkspace(workspace.id));
  }

  Future<void> _createConversation(String? workspaceId) async {
    final appState = ref.read(appStateProvider).value;
    if (appState == null) return;
    final request = await showCreateConversationDialog(
      context,
      workspaces: appState.workspaces,
      catalog: appState.catalog,
      initialWorkspaceId: workspaceId,
    );
    if (request == null) return;
    if (!mounted) return;
    await guardApi(context, () async {
      final conversation = await ref
          .read(appStateProvider.notifier)
          .createConversation(workspaceId: request.workspaceId, agentId: request.agentId, model: request.model);
      if (!mounted) return;
      setState(() {
        _workspaceId = conversation.workspaceId;
        _conversationId = conversation.id;
      });
    });
  }

  @override
  Widget build(BuildContext context) {
    return ref.watch(appStateProvider).when(
      loading: () => const Center(child: CircularProgressIndicator()),
      error: (error, _) => EmptyView('工作台加载失败：$error', icon: Icons.cloud_off),
      data: _buildPage,
    );
  }

  // 选中项对着当前数据校验：被删的工作区/对话自动回退，不残留悬空选中
  Widget _buildPage(AgentsState appState) {
    final workspaceId = appState.workspaces.any((item) => item.id == _workspaceId)
        ? _workspaceId
        : appState.workspaces.firstOrNull?.id;
    final conversations = appState.conversations.where((item) => item.workspaceId == workspaceId).toList()
      ..sort((a, b) => b.updatedAt.compareTo(a.updatedAt));
    final conversationId = conversations.any((item) => item.id == _conversationId) ? _conversationId : null;
    return Row(
      children: [
        _Sidebar(
          appState: appState,
          workspaceId: workspaceId,
          conversations: conversations,
          conversationId: conversationId,
          onSelectWorkspace: (id) => setState(() {
            _workspaceId = id;
            _conversationId = null;
          }),
          onSelectConversation: (id) => setState(() => _conversationId = id),
          onAddWorkspace: _addWorkspace,
          onRemoveWorkspace: _removeWorkspace,
          onCreateConversation: () => _createConversation(workspaceId),
        ),
        const VerticalDivider(width: 1),
        Expanded(
          child: conversationId == null
              ? const EmptyView('选择或新建一个对话', icon: Icons.forum_outlined)
              : ConversationView(
                  key: ValueKey(conversationId),
                  conversationId: conversationId,
                  onDeleted: () => setState(() => _conversationId = null),
                ),
        ),
      ],
    );
  }
}

class _Sidebar extends StatelessWidget {
  const _Sidebar({
    required this.appState,
    required this.workspaceId,
    required this.conversations,
    required this.conversationId,
    required this.onSelectWorkspace,
    required this.onSelectConversation,
    required this.onAddWorkspace,
    required this.onRemoveWorkspace,
    required this.onCreateConversation,
  });

  final AgentsState appState;
  final String? workspaceId;
  final List<ConversationRecord> conversations;
  final String? conversationId;
  final void Function(String id) onSelectWorkspace;
  final void Function(String id) onSelectConversation;
  final VoidCallback onAddWorkspace;
  final void Function(WorkspaceRecord workspace) onRemoveWorkspace;
  final VoidCallback onCreateConversation;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: 280,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _SectionHeader(label: '工作区', onAdd: onAddWorkspace),
          for (final workspace in appState.workspaces)
            ListTile(
              dense: true,
              selected: workspace.id == workspaceId,
              leading: const Icon(Icons.folder_outlined, size: 18),
              title: Text(workspace.name, style: const TextStyle(fontSize: 13), overflow: TextOverflow.ellipsis),
              trailing: PopupMenuButton<String>(
                tooltip: '工作区操作',
                iconSize: 18,
                padding: EdgeInsets.zero,
                onSelected: (action) {
                  if (action == 'remove') onRemoveWorkspace(workspace);
                },
                itemBuilder: (context) => const [
                  PopupMenuItem(value: 'remove', child: Text('移除工作区')),
                ],
              ),
              onTap: () => onSelectWorkspace(workspace.id),
            ),
          const Divider(height: 17),
          _SectionHeader(label: '对话', onAdd: onCreateConversation),
          Expanded(
            child: ListView(
              children: [
                for (final conversation in conversations)
                  ListTile(
                    dense: true,
                    selected: conversation.id == conversationId,
                    leading: StatusDot(conversation.status),
                    title: Text(
                      conversation.title.isEmpty ? '新对话' : conversation.title,
                      style: const TextStyle(fontSize: 13),
                      overflow: TextOverflow.ellipsis,
                    ),
                    onTap: () => onSelectConversation(conversation.id),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _SectionHeader extends StatelessWidget {
  const _SectionHeader({required this.label, required this.onAdd});

  final String label;
  final VoidCallback onAdd;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 8, 4),
      child: Row(
        children: [
          Expanded(child: Text(label, style: theme.textTheme.titleSmall)),
          IconButton(tooltip: '添加', onPressed: onAdd, iconSize: 18, icon: const Icon(Icons.add)),
        ],
      ),
    );
  }
}
