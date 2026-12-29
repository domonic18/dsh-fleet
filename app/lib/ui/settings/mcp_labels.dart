import 'package:material_ui/material_ui.dart';

import '../../client/dto_mcp.dart';
import '../theme/status_colors.dart';

// 宿主 mcpManager 状态 → 中文文案（aligned dsh-Go 语义）；已从配置移除但仍在注册表的条目追加标注
String mcpServerStatus(McpRunningServer? running) {
  if (running == null) return '未连接';
  final base = switch (running.state) {
    'connected' => '已连接 · ${running.toolCount ?? 0} 个工具',
    'connecting' || 'reconnecting' => '连接中',
    'waiting-authorization' => '等待授权',
    'waiting-credentials' => '等待凭据',
    'failed' => '失败',
    'disabled' || 'closed' => '已停',
    _ => running.state,
  };
  return running.configured ? base : '$base · 已移除';
}

Color mcpServerStatusColor(BuildContext context, McpRunningServer? running) {
  final colors = AppStatusColors.of(context);
  return switch (running?.state) {
    'connected' => colors.ok,
    'connecting' || 'reconnecting' => colors.running,
    'waiting-authorization' || 'waiting-credentials' => colors.pending,
    'failed' => colors.failed,
    _ => colors.muted,
  };
}
