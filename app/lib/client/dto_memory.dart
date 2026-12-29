/// 机器人记忆（服务端 `WorkspaceMemoryView` 镜像）：工作区根 AGENTS.md + CLAUDE.md 的引用状态
class BotMemory {
  const BotMemory({
    required this.path,
    required this.exists,
    required this.content,
    required this.claudeExists,
    required this.claudeImportsAgents,
  });

  factory BotMemory.fromJson(Map<String, dynamic> json) {
    final claude = json['claudeMd'] as Map<String, dynamic>? ?? const {};
    return BotMemory(
      path: json['path'] as String,
      exists: json['exists'] as bool,
      content: json['content'] as String? ?? '',
      claudeExists: claude['exists'] as bool? ?? false,
      claudeImportsAgents: claude['importsAgents'] as bool? ?? false,
    );
  }

  final String path;
  final bool exists;
  final String content;
  final bool claudeExists;
  final bool claudeImportsAgents;
}
