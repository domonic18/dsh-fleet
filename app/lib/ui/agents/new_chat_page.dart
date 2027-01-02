import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../client/dto.dart';
import '../../client/dto_devices.dart';
import '../../state/app_state.dart';
import '../../state/conversation.dart';
import '../../state/devices_state.dart';
import '../../state/dsh_state.dart';
import '../../state/session_selection.dart';
import '../../state/shell_nav.dart';
import '../common/guard.dart';
import '../common/page_frame.dart';
import '../devices/device_actions.dart';
import '../devices/device_dialogs.dart';
import 'bot_actions.dart';
import 'list_groups.dart';

/// 全页新建对话（设计图 06，仿 orca）：首条任务输入 + Agent 胶囊 + 主机选择器 + 机器人 / 工作目录选择。
/// 与现有「在选中机器人下新建对话」对话框并存；模型 / 权限 / 思考深度沿用 Agent 默认，进会话后可改
class NewChatPage extends ConsumerStatefulWidget {
  const NewChatPage({this.initialWorkspaceId, this.initialDshAgent = false, super.key});

  final String? initialWorkspaceId;
  final bool initialDshAgent;

  static Future<void> open(BuildContext context, {String? initialWorkspaceId, bool dshAgent = false}) =>
      Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (_) => NewChatPage(initialWorkspaceId: initialWorkspaceId, initialDshAgent: dshAgent),
        ),
      );

  @override
  ConsumerState<NewChatPage> createState() => _NewChatPageState();
}

class _NewChatPageState extends ConsumerState<NewChatPage> {
  final _text = TextEditingController();
  String? _deviceId;
  String? _workspaceId;
  String _agentId = '';
  bool _dsh = false;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _workspaceId = widget.initialWorkspaceId;
    _dsh = widget.initialDshAgent;
    final appState = ref.read(appStateProvider).value;
    _deviceId = appState?.workspaces.byId(_workspaceId)?.deviceId;
    final agents = _availableAgents(appState);
    if (!_dsh) _agentId = agents.firstOrNull?.id ?? '';
  }

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  // 只列所选主机上可用的 Agent：远端工作区配本机 Agent 会在远端按同名 Agent 建出对话（服务端也会 400 拦下）
  List<CatalogItem> _availableAgents(AgentsState? appState) => [
    for (final item in appState?.catalog ?? const <CatalogItem>[])
      if (item.available && item.deviceId == _deviceId) item,
  ];

  // 没有选中机器人时默认落本机首个机器人（否则发送钮一直禁用）；目录快照未到时返回 null
  String? _resolvedWorkspaceId(AgentsState? appState) => _workspaceId ?? _botsOfHost(appState).firstOrNull?.id;

  List<WorkspaceRecord> _botsOfHost(AgentsState? appState) => [
    for (final workspace in appState?.workspaces ?? const <WorkspaceRecord>[])
      if (workspace.deviceId == _deviceId) workspace,
  ];

  void _selectHost(String? deviceId) {
    setState(() {
      _deviceId = deviceId;
      final bots = _botsOfHost(ref.read(appStateProvider).value);
      if (!bots.any((bot) => bot.id == _workspaceId)) _workspaceId = bots.firstOrNull?.id;
      // 换主机后 Agent 也要跟着换（DSH 只在本机可用）
      if (deviceId != null) _dsh = false;
      _agentId = _availableAgents(ref.read(appStateProvider).value).firstOrNull?.id ?? '';
    });
    final device = deviceId == null ? null : ref.read(devicesProvider).byId(deviceId);
    if (device != null && !device.online) reconnectDeviceFlow(context, ref, device.id);
  }

  Future<void> _hostMenuAction(String action) async {
    if (action == 'add') {
      await showAddDeviceDialog(context);
      return;
    }
    if (action == 'manage' && mounted) {
      Navigator.of(context).pop();
      ref.read(shellPageProvider.notifier).select(ShellPage.devices);
    }
  }

  Future<void> _newBot() async {
    final workspace = await createBotFlow(context, ref, deviceId: _deviceId);
    if (workspace != null && mounted) setState(() => _workspaceId = workspace.id);
  }

  // 派生而非在 build 里改字段：DSH 引擎没就绪或选了远程主机（DSH 不走聚合代理）时回落到 Agent
  bool _useDsh(AgentsState? appState) {
    final device = _deviceId == null ? null : ref.read(devicesProvider).byId(_deviceId!);
    return _dsh && device == null && ref.read(dshStateProvider).value?.engine == 'ready';
  }

  String _agentIdOf(AgentsState? appState) {
    final agents = _availableAgents(appState);
    return agents.any((agent) => agent.id == _agentId) ? _agentId : (agents.firstOrNull?.id ?? '');
  }

  Future<void> _submit() async {
    final appState = ref.read(appStateProvider).value;
    final workspace = appState?.workspaces.byId(_resolvedWorkspaceId(appState));
    final device = _deviceId == null ? null : ref.read(devicesProvider).byId(_deviceId!);
    if (workspace == null || _busy || (device != null && !device.online)) return;
    setState(() => _busy = true);
    final text = _text.text.trim();
    final dsh = _useDsh(appState);
    final agentId = _agentIdOf(appState);
    try {
      // 失败时留在本页（输入不丢），只有成功才返回工作台
      final ok = await guardApi(context, () async {
        if (dsh) {
          final notifier = ref.read(dshStateProvider.notifier);
          final session = await notifier.createSession(cwd: workspace.path);
          ref.read(sessionSelectionProvider.notifier).selectSession(session.sessionId, workspaceId: workspace.id);
          if (text.isNotEmpty) await ref.read(dshSessionProvider(session.sessionId).notifier).prompt(text);
        } else {
          final conversation = await ref
              .read(appStateProvider.notifier)
              .createConversation(workspaceId: workspace.id, agentId: agentId);
          ref.read(sessionSelectionProvider.notifier).selectConversation(conversation.id, workspaceId: workspace.id);
          if (text.isNotEmpty) await ref.read(conversationProvider(conversation.id).notifier).prompt(text);
        }
      });
      if (ok && mounted) Navigator.of(context).pop();
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final appState = ref.watch(appStateProvider).value;
    final devices = ref.watch(devicesProvider).devices;
    final agents = _availableAgents(appState);
    final bots = _botsOfHost(appState);
    final workspace = bots.byId(_resolvedWorkspaceId(appState));
    final device = _deviceId == null ? null : ref.watch(devicesProvider).byId(_deviceId!);
    final dshAvailable = device == null && ref.watch(dshStateProvider).value?.engine == 'ready';
    final dsh = _dsh && dshAvailable;
    final agentId = _agentIdOf(appState);
    // 远端设备必须在线才能发（代理对离线设备一律 409）；连接中 / 离线时禁用发送
    final hostReady = device == null || device.online;
    return PushedPage(
      child: Align(
        alignment: Alignment.topCenter,
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(24, 88, 24, 32),
          child: SizedBox(
            width: 680,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Center(
                  child: Text('今天要做什么？', style: theme.textTheme.headlineMedium?.copyWith(fontWeight: FontWeight.w700)),
                ),
                const SizedBox(height: 28),
                Container(
                  decoration: BoxDecoration(
                    color: scheme.surfaceContainerLow,
                    border: Border.all(color: scheme.outlineVariant),
                    borderRadius: BorderRadius.circular(16),
                  ),
                  padding: const EdgeInsets.fromLTRB(16, 12, 16, 10),
                  child: Column(
                    children: [
                      TextField(
                        controller: _text,
                        maxLines: 4,
                        minLines: 3,
                        decoration: const InputDecoration(hintText: '描述任务，创建对话并直接发送（留空则只创建）', border: InputBorder.none),
                      ),
                      Row(
                        children: [
                          const Spacer(),
                          _Capsule(
                            label: dsh
                                ? 'DSH'
                                : agents.where((agent) => agent.id == agentId).firstOrNull?.label ?? '选择 Agent',
                            items: [
                              for (final agent in agents) PopupMenuItem(value: agent.id, child: Text(agent.label)),
                              if (dshAvailable) const PopupMenuItem(value: '__dsh__', child: Text('DSH')),
                            ],
                            onSelected: (value) => setState(() {
                              _dsh = value == '__dsh__';
                              if (value != '__dsh__') _agentId = value;
                            }),
                          ),
                          const SizedBox(width: 10),
                          IconButton.filled(
                            tooltip: '创建对话',
                            onPressed: workspace == null || _busy || !hostReady || (!dsh && agentId.isEmpty)
                                ? null
                                : _submit,
                            icon: _busy
                                ? const SizedBox(
                                    width: 16,
                                    height: 16,
                                    child: CircularProgressIndicator(strokeWidth: 2),
                                  )
                                : const Icon(Icons.arrow_upward, size: 20),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 12),
                Row(
                  children: [
                    _Capsule(
                      icon: Icons.computer_outlined,
                      label: device == null ? '这台电脑' : device.name,
                      items: [
                        const PopupMenuItem(value: '__local__', child: Text('这台电脑（默认）')),
                        for (final item in devices)
                          PopupMenuItem(
                            value: item.id,
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Flexible(child: Text(item.name, overflow: TextOverflow.ellipsis)),
                                const SizedBox(width: 8),
                                Text(item.online ? '在线' : '连接', style: theme.textTheme.labelSmall),
                              ],
                            ),
                          ),
                        const PopupMenuDivider(),
                        const PopupMenuItem(value: '__add__', child: Text('＋ 添加主机')),
                        const PopupMenuItem(value: '__manage__', child: Text('⚙ 管理主机')),
                      ],
                      onSelected: (value) {
                        if (value == '__local__') _selectHost(null);
                        if (value == '__add__' || value == '__manage__') _hostMenuAction(value);
                        if (value != '__local__' && value != '__add__' && value != '__manage__') _selectHost(value);
                      },
                    ),
                    const SizedBox(width: 10),
                    _Capsule(
                      icon: Icons.folder_outlined,
                      label: workspace == null ? '机器人 / 工作目录' : workspace.name,
                      items: [
                        for (final bot in bots)
                          PopupMenuItem(
                            value: bot.id,
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Flexible(child: Text(bot.name, overflow: TextOverflow.ellipsis)),
                                const SizedBox(width: 8),
                                Flexible(
                                  child: Text(
                                    abbreviateDir(bot.path, appState?.home ?? ''),
                                    style: theme.textTheme.labelSmall,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        if (bots.isNotEmpty) const PopupMenuDivider(),
                        const PopupMenuItem(value: '__new__', child: Text('＋ 新机器人…')),
                      ],
                      onSelected: (value) {
                        if (value == '__new__') _newBot();
                        if (value != '__new__') setState(() => _workspaceId = value);
                      },
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                Text(switch (device) {
                  null => '对话在本机创建；模型与权限沿用 Agent 默认，进会话后可改',
                  final item when item.online && agents.isEmpty => '「${item.name}」上没有可用的 Agent，请先在这台主机上安装',
                  final item when item.online => '对话在「${item.name}」上创建；模型与权限沿用 Agent 默认，进会话后可改',
                  final item when item.status == DeviceStatus.connecting => '正在连接「${item.name}」，连上后才能发送',
                  final item => '「${item.name}」当前离线，先在设备页连接；DSH 仅本机可用',
                }, style: theme.textTheme.labelSmall?.copyWith(color: scheme.onSurfaceVariant)),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _Capsule extends StatelessWidget {
  const _Capsule({required this.label, required this.items, required this.onSelected, this.icon});

  final String label;
  final IconData? icon;
  final List<PopupMenuEntry<String>> items;
  final void Function(String value) onSelected;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return PopupMenuButton<String>(
      onSelected: onSelected,
      itemBuilder: (context) => items,
      child: Container(
        height: 30,
        padding: const EdgeInsets.symmetric(horizontal: 12),
        decoration: BoxDecoration(
          color: scheme.surfaceContainer,
          borderRadius: BorderRadius.circular(999),
          border: Border.all(color: scheme.outlineVariant),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (icon != null) ...[Icon(icon, size: 15, color: scheme.onSurfaceVariant), const SizedBox(width: 6)],
            Flexible(
              child: Text(label, style: Theme.of(context).textTheme.bodySmall, overflow: TextOverflow.ellipsis),
            ),
            const SizedBox(width: 4),
            Icon(Icons.arrow_drop_down, size: 16, color: scheme.onSurfaceVariant),
          ],
        ),
      ),
    );
  }
}
