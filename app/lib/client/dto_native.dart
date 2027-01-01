// 尚未导入 fleet 的 Claude Code 原生历史会话摘要（服务端只扫描已登记工作区的 Claude projects 桶）
class NativeClaudeSession {
  const NativeClaudeSession({
    required this.sessionId,
    required this.title,
    required this.preview,
    required this.updatedAt,
  });

  factory NativeClaudeSession.fromJson(Map<String, dynamic> json) =>
      NativeClaudeSession(
        sessionId: json['sessionId'] as String,
        title: json['title'] as String,
        preview: (json['preview'] as String?) ?? '',
        updatedAt: json['updatedAt'] as String,
      );

  final String sessionId;
  final String title;
  final String preview;
  final String updatedAt;
}
