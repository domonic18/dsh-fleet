import 'package:material_ui/material_ui.dart';

// 对话列表里按 Agent 区分图标：已知 id 前缀优先，其余按 kind 回落
IconData agentIcon(String agentId, String kind) {
  final id = agentId.toLowerCase();
  if (id.startsWith('claude')) return Icons.auto_awesome;
  if (id.startsWith('codex')) return Icons.terminal;
  if (id.startsWith('workbuddy')) return Icons.handyman_outlined;
  if (id.startsWith('dsh') || id.startsWith('deepseek')) return dshAgentIcon;
  return switch (kind) {
    'claude-code' => Icons.auto_awesome,
    'codex' => Icons.terminal,
    'workbuddy' => Icons.handyman_outlined,
    'acp' => Icons.extension_outlined,
    _ => Icons.smart_toy_outlined,
  };
}

const dshAgentIcon = Icons.psychology_outlined;
