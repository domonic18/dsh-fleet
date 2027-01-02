import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../client/dto.dart';
import '../../../state/app_state.dart';
import '../../../state/dsh_state.dart';
import '../../../state/prefs.dart';
import '../../../state/session_selection.dart';
import '../../common/panel_toggle.dart';
import '../../common/widgets.dart';
import '../../devices/device_group_header.dart';
import '../../devices/device_groups.dart';
import '../../../state/devices_state.dart';
import '../../shell/sidebar_frame.dart';
import 'bot_overview.dart';
import 'bot_row.dart';
import 'conversation_list_column.dart';
import '../list_groups.dart';

/// 对话页侧栏（两列并排）：左列机器人过滤列表（搜索 + 筛选 chips + 机器人行），右列选中机器人的会话列表。
/// 数据与选中态直接读 Riverpod（目录快照、DSH 会话目录、生效选中、会话列收起偏好），只把两个弹窗流程留给页面
class AgentsSidebar extends ConsumerStatefulWidget {
  const AgentsSidebar({required this.onAddBot, required this.onCreateConversation, super.key});

  // deviceId == null = 本机；非空 = 在该远程设备上创建机器人
  final void Function(String? deviceId) onAddBot;
  final void Function(String workspaceId) onCreateConversation;

  @override
  ConsumerState<AgentsSidebar> createState() => _AgentsSidebarState();
}

class _AgentsSidebarState extends ConsumerState<AgentsSidebar> {
  final _searchController = TextEditingController();
  String _query = '';
  ConversationFilter _filter = ConversationFilter.all;

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  void _clearQuery() {
    _searchController.clear();
    setState(() => _query = '');
  }

  @override
  Widget build(BuildContext context) {
    final appState = ref.watch(appStateProvider).value;
    final workspaces = appState?.workspaces ?? const <WorkspaceRecord>[];
    final conversations = appState?.conversations ?? const <ConversationRecord>[];
    final dshSessions = ref.watch(dshStateProvider).value?.sessions ?? const <SessionSummary>[];
    final pendingRequests = appState?.pendingRequests ?? const <String, int>{};
    final selection = ref.watch(effectiveSelectionProvider);
    // 会话列（第二列）默认收起；收起时只渲染机器人列，机器人列头露「展开会话列表」钮
    final conversationCollapsed = ref.watch(prefsProvider.select((prefs) => prefs.conversationColumnCollapsed));
    final summaries = buildBotSummaries(
      workspaces,
      conversations,
      dshSessions: dshSessions,
      pendingRequests: pendingRequests,
      filter: _filter,
      query: _query,
    );
    final selected = workspaces.byId(selection.workspaceId);
    // 选中的空草稿（列表天然不含），在会话列最前常显
    final selectedDraft = switch (selection) {
      ConversationSelection(:final conversationId) =>
        conversations.where((item) => item.id == conversationId && isEmptyDraft(item)).firstOrNull,
      _ => null,
    };
    return Row(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SidePanel(
          width: botColumnWidth,
          child: _buildBotColumn(context, summaries, selected?.id, conversationCollapsed),
        ),
        if (!conversationCollapsed) ...[
          const VerticalDivider(width: shellDividerWidth),
          SidePanel(
            child: ConversationListColumn(
              summary: selected == null
                  ? null
                  : buildBotSummary(
                      selected,
                      conversations,
                      dshSessions: dshSessions,
                      pendingRequests: pendingRequests,
                    ),
              selection: selection,
              selectedDraft: selectedDraft,
              agentLabels: {for (final item in appState?.catalog ?? const <CatalogItem>[]) item.id: item.label},
              onSelectConversation: ref.read(sessionSelectionProvider.notifier).selectConversation,
              onSelectSession: ref.read(sessionSelectionProvider.notifier).selectSession,
              onConversationDeleted: ref.read(sessionSelectionProvider.notifier).forgetDeleted,
              onConversationRestored: ref.read(sessionSelectionProvider.notifier).restoreDeleted,
              onCreateConversation: selected == null ? null : () => widget.onCreateConversation(selected.id),
              onCollapse: ref.read(prefsProvider.notifier).toggleConversationColumnCollapsed,
            ),
          ),
        ],
      ],
    );
  }

  Widget _buildBotList(BuildContext context, List<BotSummary> summaries, String? selectedWorkspaceId) {
    final groups = groupBotsByDevice(summaries, ref.watch(devicesProvider).devices);
    final grouped = showDeviceGroupHeaders(groups);
    // 搜索 / 筛选时只留有机器人的分组；平时空分组也留分组头（可从分组头在该设备上添加机器人）
    final showEmptyGroups = _query.isEmpty && _filter == ConversationFilter.all;
    final items = <Widget>[
      for (final group in groups) ...[
        if (grouped && (group.bots.isNotEmpty || showEmptyGroups))
          DeviceGroupHeader(device: group.device, name: group.name, onAddBot: widget.onAddBot),
        // 离线设备的机器人置灰不可点（分组头菜单仍可重连 / 移除）
        if (group.bots.isNotEmpty)
          Opacity(
            opacity: group.online ? 1 : 0.45,
            child: IgnorePointer(
              ignoring: !group.online,
              child: Column(
                children: [
                  for (final summary in group.bots)
                    BotRow(
                      key: ValueKey('bot-${summary.workspace.id}'),
                      summary: summary,
                      selected: summary.workspace.id == selectedWorkspaceId,
                      onSelect: () => ref.read(sessionSelectionProvider.notifier).selectWorkspace(summary.workspace.id),
                    ),
                ],
              ),
            ),
          ),
      ],
    ];
    return ListView.builder(
      padding: const EdgeInsets.fromLTRB(4, 2, 4, 8),
      itemCount: items.length,
      itemBuilder: (context, index) => items[index],
    );
  }

  Widget _buildBotColumn(
    BuildContext context,
    List<BotSummary> summaries,
    String? selectedWorkspaceId,
    bool conversationCollapsed,
  ) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final noBots = summaries.isEmpty && _query.isEmpty && _filter == ConversationFilter.all;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(10, 4, 6, 2),
          child: SizedBox(
            height: 28,
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    '机器人 · ${ref.watch(appStateProvider).value?.workspaces.length ?? 0}',
                    style: theme.textTheme.labelSmall?.copyWith(
                      fontSize: 12,
                      color: scheme.onSurfaceVariant,
                      fontWeight: FontWeight.w600,
                      letterSpacing: 0.8,
                    ),
                  ),
                ),
                SidebarIconButton(icon: Icons.add_rounded, tooltip: '创建机器人', onPressed: () => widget.onAddBot(null)),
                if (conversationCollapsed)
                  PanelToggleButton(
                    side: PanelSide.right,
                    tooltip: '展开会话列表',
                    onPressed: ref.read(prefsProvider.notifier).toggleConversationColumnCollapsed,
                  ),
              ],
            ),
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(10, 6, 10, 2),
          child: TextField(
            controller: _searchController,
            style: theme.textTheme.bodySmall,
            textAlignVertical: TextAlignVertical.center,
            decoration: InputDecoration(
              hintText: '搜索机器人',
              hintStyle: theme.textTheme.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
              isDense: true,
              constraints: const BoxConstraints.tightFor(height: 34),
              contentPadding: const EdgeInsets.symmetric(vertical: 8),
              filled: true,
              fillColor: scheme.surfaceContainerLow,
              prefixIcon: Icon(Icons.search, size: 15, color: scheme.onSurfaceVariant),
              prefixIconConstraints: const BoxConstraints(minWidth: 28, minHeight: 34),
              suffixIcon: _query.isEmpty
                  ? null
                  : Tooltip(
                      message: '清除搜索',
                      child: InkWell(
                        customBorder: const CircleBorder(),
                        onTap: _clearQuery,
                        child: Icon(Icons.close, size: 14, color: scheme.onSurfaceVariant),
                      ),
                    ),
              suffixIconConstraints: const BoxConstraints(minWidth: 26, minHeight: 34),
              border: OutlineInputBorder(borderSide: BorderSide.none, borderRadius: BorderRadius.circular(9)),
            ),
            onChanged: (value) => setState(() => _query = value),
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(10, 4, 10, 2),
          child: SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: [
                for (final (i, entry) in conversationFilterLabels.entries.indexed) ...[
                  if (i > 0) const SizedBox(width: 4),
                  _FilterChip(
                    label: entry.value,
                    selected: entry.key == _filter,
                    onTap: () => setState(() => _filter = entry.key),
                  ),
                ],
              ],
            ),
          ),
        ),
        Expanded(
          // 一个机器人都没有但已添加了设备：仍渲染分组头（否则新设备没有入口）
          child: summaries.isEmpty && !(noBots && ref.watch(devicesProvider).devices.isNotEmpty)
              ? EmptyView(noBots ? '还没有机器人' : '没有匹配的机器人', icon: noBots ? Icons.smart_toy_outlined : Icons.search_off)
              : _buildBotList(context, summaries, selectedWorkspaceId),
        ),
      ],
    );
  }
}

class _FilterChip extends StatelessWidget {
  const _FilterChip({required this.label, required this.selected, required this.onTap});

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Semantics(
      button: true,
      selected: selected,
      label: label,
      excludeSemantics: true,
      child: Material(
        color: selected ? scheme.onSurface : scheme.onSurface.withValues(alpha: 0.06),
        shape: const StadiumBorder(),
        child: InkWell(
          customBorder: const StadiumBorder(),
          onTap: onTap,
          child: SizedBox(
            height: 26,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 10),
              child: Center(
                child: Text(
                  label,
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
                    color: selected ? scheme.surface : scheme.onSurfaceVariant,
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
