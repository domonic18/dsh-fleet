import 'package:material_ui/material_ui.dart';

import '../../client/dto_mcp.dart';
import '../common/fleet_dialog.dart';
import '../theme/status_colors.dart';

Future<void> showMcpProbeDialog(BuildContext context, {required String name, required McpProbeResult result}) {
  return showDialog<void>(
    context: context,
    builder: (context) => FleetDialog(
      title: '连接测试 · $name',
      actions: [DialogPrimaryButton(label: '关闭', onPressed: () => Navigator.of(context).pop())],
      child: _ProbeBody(result: result),
    ),
  );
}

class _ProbeBody extends StatelessWidget {
  const _ProbeBody({required this.result});

  final McpProbeResult result;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final colors = AppStatusColors.of(context);
    final ok = result.ok;
    final accent = ok ? colors.ok : colors.failed;
    final serverName = result.serverName;
    final serverVersion = result.serverVersion;
    final serverInfo = serverName == null ? null : [serverName, ?serverVersion].join(' ');
    final labelStyle = TextStyle(fontSize: 12.5, color: scheme.onSurfaceVariant);
    final valueStyle = TextStyle(fontSize: 13, color: scheme.onSurface);
    Widget row(String label, String value) => Padding(
      padding: const EdgeInsets.only(top: 8),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(width: 72, child: Text(label, style: labelStyle)),
          Expanded(child: Text(value, style: valueStyle)),
        ],
      ),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        Row(
          children: [
            Icon(ok ? Icons.check_circle_outline : Icons.error_outline, size: 20, color: accent),
            const SizedBox(width: 8),
            Text(
              ok ? '连接成功' : '连接失败',
              style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600, color: scheme.onSurface),
            ),
          ],
        ),
        row('耗时', '${result.durationMs} ms'),
        if (ok) ...[
          if (serverInfo != null) row('服务器', serverInfo),
          row('工具数', result.toolNames.isEmpty ? '0' : '${result.toolNames.length}${result.truncated ? '（已截断）' : ''}'),
          if (result.toolNames.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  for (final tool in result.toolNames)
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                      decoration: BoxDecoration(
                        color: scheme.surfaceContainerHigh,
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: Text(
                        tool,
                        style: TextStyle(fontFamily: 'monospace', fontSize: 12, color: scheme.onSurface),
                      ),
                    ),
                ],
              ),
            ),
        ] else ...[
          if (result.stage != null) row('阶段', result.stage == 'list' ? '列出工具' : '连接'),
          if (result.message != null && result.message!.isNotEmpty) row('原因', result.message!),
        ],
        if (result.cleanupError != null && result.cleanupError!.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 10),
            child: Text('清理失败：${result.cleanupError}', style: TextStyle(fontSize: 12, color: scheme.error)),
          ),
        if (!result.closeConfirmed)
          Padding(
            padding: const EdgeInsets.only(top: 10),
            child: Text('连接未确认关闭，可能残留子进程', style: TextStyle(fontSize: 12, color: colors.pending)),
          ),
      ],
    );
  }
}
