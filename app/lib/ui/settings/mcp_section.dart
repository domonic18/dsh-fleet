import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../client/api.dart';
import '../../client/dto_mcp.dart';
import '../../state/mcp_state.dart';
import '../common/guard.dart';
import '../common/notices.dart';
import '../common/settings_kit.dart';
import '../common/widgets.dart';
import 'mcp_labels.dart';
import 'mcp_probe_dialog.dart';
import 'mcp_server_form_page.dart';

/// 设置页「MCP」分区：mcp-manager 配置读写 + 宿主 watch 流实时状态
class McpSection extends ConsumerWidget {
  const McpSection({super.key});

  Future<void> _probe(BuildContext context, WidgetRef ref, String name) async {
    try {
      final result = await ref.read(mcpConfigProvider.notifier).probe(name);
      if (!context.mounted) return;
      await showMcpProbeDialog(context, name: name, result: result);
    } on ApiException catch (error) {
      if (context.mounted) showNotice(context, error.message);
    }
  }

  Future<void> _restart(BuildContext context, WidgetRef ref, String name) async {
    await guardApi(context, () async {
      await ref.read(mcpConfigProvider.notifier).restart(name);
      if (context.mounted) showNotice(context, '已请求重启「$name」');
    });
  }

  Future<void> _delete(BuildContext context, WidgetRef ref, String name) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('删除 MCP 服务器？'),
        content: Text('「$name」将从配置中移除，对应工具不再可用。'),
        actions: [
          TextButton(onPressed: () => Navigator.of(context).pop(false), child: const Text('取消')),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: Theme.of(context).colorScheme.error),
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('删除'),
          ),
        ],
      ),
    );
    if (confirmed != true || !context.mounted) return;
    await guardApi(context, () => ref.read(mcpConfigProvider.notifier).remove(name));
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final config = ref.watch(mcpConfigProvider);
    final running = ref.watch(mcpRunningProvider);
    return SettingsPageBody(
      title: 'MCP',
      subtitle: '管理 DSH 会话可用的 MCP 服务器；配置写入 user 层，运行状态由引擎实时推送',
      children: [
        config.when(
          loading: () => const Padding(
            padding: EdgeInsets.all(24),
            child: Center(child: CircularProgressIndicator()),
          ),
          error: (error, _) => EmptyView('MCP 配置加载失败：$error', icon: Icons.cloud_off),
          data: (state) => _ServersGroup(
            state: state,
            running: {for (final server in running) server.name: server},
            onAdd: () => Navigator.of(context).push(McpServerFormPage.route()),
            onEdit: (record) => Navigator.of(context).push(McpServerFormPage.route(server: record)),
            onProbe: (name) => _probe(context, ref, name),
            onRestart: (name) => _restart(context, ref, name),
            onDelete: (name) => _delete(context, ref, name),
            onToggle: (name, enabled) =>
                guardApi(context, () => ref.read(mcpConfigProvider.notifier).setEnabled(name, enabled)),
          ),
        ),
      ],
    );
  }
}

class _ServersGroup extends StatelessWidget {
  const _ServersGroup({
    required this.state,
    required this.running,
    required this.onAdd,
    required this.onEdit,
    required this.onProbe,
    required this.onRestart,
    required this.onDelete,
    required this.onToggle,
  });

  final McpState state;
  final Map<String, McpRunningServer> running;
  final VoidCallback onAdd;
  final void Function(McpServerRecord record) onEdit;
  final void Function(String name) onProbe;
  final void Function(String name) onRestart;
  final void Function(String name) onDelete;
  final void Function(String name, bool enabled) onToggle;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final configuredNames = {for (final server in state.servers) server.name};
    final lingering = [
      for (final server in running.values)
        if (!configuredNames.contains(server.name)) server,
    ];
    final rows = <Widget>[
      for (final record in state.servers)
        _McpServerTile(
          name: record.name,
          entry: record.entry,
          running: running[record.name],
          writable: state.writable,
          onEdit: () => onEdit(record),
          onToggle: (enabled) => onToggle(record.name, enabled),
          onProbe: () => onProbe(record.name),
          onRestart: () => onRestart(record.name),
          onDelete: () => onDelete(record.name),
          canDelete: record.own,
        ),
      for (final server in lingering)
        _McpServerTile(
          name: server.name,
          entry: null,
          running: server,
          writable: false,
          onEdit: null,
          onToggle: null,
          onProbe: null,
          onRestart: () => onRestart(server.name),
          onDelete: null,
          canDelete: false,
        ),
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SettingsGroupTitle(
          'MCP 服务器',
          trailing: IconButton(
            tooltip: '添加 MCP 服务器',
            onPressed: state.writable ? onAdd : null,
            icon: const Icon(Icons.add_rounded, size: 18),
            padding: EdgeInsets.zero,
            constraints: const BoxConstraints.tightFor(width: 28, height: 28),
            style: IconButton.styleFrom(
              backgroundColor: scheme.surfaceContainerHigh,
              foregroundColor: scheme.onSurface,
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(9)),
            ),
          ),
        ),
        if (rows.isEmpty)
          const SettingsGroupCard(
            children: [
              SettingsRow(
                icon: Icons.hub_outlined,
                title: '还没有 MCP 服务器',
                subtitle: '点右上角 + 添加，stdio 本地进程与 Streamable HTTP 均可',
              ),
            ],
          )
        else
          SettingsGroupCard(footnote: state.writable ? '保存后即时生效；运行状态由宿主实时推送' : '当前配置为只读', children: rows),
      ],
    );
  }
}

class _McpServerTile extends StatelessWidget {
  const _McpServerTile({
    required this.name,
    required this.entry,
    required this.running,
    required this.writable,
    required this.onEdit,
    required this.onToggle,
    required this.onProbe,
    required this.onRestart,
    required this.onDelete,
    required this.canDelete,
  });

  final String name;
  final McpServerEntry? entry;
  final McpRunningServer? running;
  final bool writable;
  final VoidCallback? onEdit;
  final ValueChanged<bool>? onToggle;
  final VoidCallback? onProbe;
  final VoidCallback onRestart;
  final VoidCallback? onDelete;
  final bool canDelete;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final entry = this.entry;
    final status = mcpServerStatus(running);
    final target = entry?.target ?? '';
    final lastError = running?.lastError;
    return InkWell(
      key: ValueKey('mcp-row-$name'),
      borderRadius: BorderRadius.circular(14),
      onTap: onEdit,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 8, 4, 8),
        child: Row(
          children: [
            Tooltip(
              message: status,
              child: Icon(Icons.circle, size: 9, color: mcpServerStatusColor(context, running)),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    name,
                    style: TextStyle(fontSize: 15, height: 1.4, color: scheme.onSurface),
                    overflow: TextOverflow.ellipsis,
                  ),
                  const SizedBox(height: 2),
                  Text(
                    target.isEmpty ? status : '$status · $target',
                    style: TextStyle(fontSize: 12, height: 1.45, color: scheme.onSurfaceVariant),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  ),
                  if (lastError != null && lastError.isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.only(top: 2),
                      child: Text(
                        lastError,
                        style: TextStyle(fontSize: 12, height: 1.45, color: scheme.error),
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                ],
              ),
            ),
            if (entry != null && writable) Switch(value: entry.enabled, onChanged: onToggle),
            PopupMenuButton<String>(
              tooltip: '服务器操作',
              iconSize: 18,
              padding: EdgeInsets.zero,
              onSelected: (action) {
                switch (action) {
                  case 'probe':
                    onProbe?.call();
                  case 'restart':
                    onRestart();
                  case 'delete':
                    onDelete?.call();
                }
              },
              itemBuilder: (context) => [
                if (onProbe != null) const PopupMenuItem(value: 'probe', child: Text('测试连接')),
                const PopupMenuItem(value: 'restart', child: Text('重启')),
                if (canDelete && onDelete != null) const PopupMenuItem(value: 'delete', child: Text('删除')),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
