// 纯 Dart DTO：MCP 服务器配置、运行状态、连接测试与技能目录（镜像 /api/dsh/mcp 与 /api/dsh/skills 响应形状）
class McpServerEntry {
  const McpServerEntry({
    required this.transport,
    this.command = '',
    this.args = const [],
    this.env = const {},
    this.cwd = '',
    this.url = '',
    this.headers = const {},
    this.enabled = true,
    this.toolLoading = 'eager',
    this.toolCallTimeoutMs,
    this.startupTimeoutMs,
    this.closeTimeoutMs,
    this.reconnect,
    this.oauth,
  });

  factory McpServerEntry.fromJson(Map<String, dynamic> json) => McpServerEntry(
    transport: json['transport'] as String? ?? 'stdio',
    command: json['command'] as String? ?? '',
    args: [
      for (final item in json['args'] as List? ?? const [])
        if (item is String) item,
    ],
    env: _stringMap(json['env']),
    cwd: json['cwd'] as String? ?? '',
    url: json['url'] as String? ?? '',
    headers: _stringMap(json['headers']),
    enabled: json['enabled'] as bool? ?? true,
    toolLoading: json['toolLoading'] as String? ?? 'eager',
    toolCallTimeoutMs: json['toolCallTimeoutMs'] as num?,
    startupTimeoutMs: json['startupTimeoutMs'] as num?,
    closeTimeoutMs: json['closeTimeoutMs'] as num?,
    reconnect: json['reconnect'] is Map ? Map<String, dynamic>.from(json['reconnect'] as Map) : null,
    oauth: json['oauth'] is Map ? Map<String, dynamic>.from(json['oauth'] as Map) : null,
  );

  final String transport;
  final String command;
  final List<String> args;
  final Map<String, String> env;
  final String cwd;
  final String url;
  final Map<String, String> headers;
  final bool enabled;
  final String toolLoading;
  final num? toolCallTimeoutMs;
  final num? startupTimeoutMs;
  final num? closeTimeoutMs;
  final Map<String, dynamic>? reconnect;
  final Map<String, dynamic>? oauth;

  bool get isHttp => transport == 'streamable-http';

  String get target => isHttp ? url : command;

  // 只带当前传输方式的键；表单不编辑的 oauth/reconnect/超时原样带回
  Map<String, dynamic> toPayload() => {
    'transport': transport,
    'enabled': enabled,
    'toolLoading': toolLoading,
    if (toolCallTimeoutMs != null) 'toolCallTimeoutMs': toolCallTimeoutMs,
    if (startupTimeoutMs != null) 'startupTimeoutMs': startupTimeoutMs,
    if (closeTimeoutMs != null) 'closeTimeoutMs': closeTimeoutMs,
    if (reconnect != null) 'reconnect': reconnect,
    if (isHttp) ...{
      'url': url,
      'headers': headers,
      if (oauth != null) 'oauth': oauth,
    } else ...{
      'command': command,
      'args': args,
      'env': env,
      'cwd': cwd,
    },
  };
}

Map<String, String> _stringMap(Object? raw) {
  if (raw is! Map) return const {};
  return {
    for (final entry in raw.entries)
      if (entry.value is String) entry.key.toString(): entry.value as String,
  };
}

class McpServerRecord {
  const McpServerRecord({required this.name, required this.entry, required this.own});

  factory McpServerRecord.fromJson(Map<String, dynamic> json) => McpServerRecord(
    name: json['name'] as String,
    entry: McpServerEntry.fromJson(json['entry'] as Map<String, dynamic>? ?? const {}),
    own: json['own'] as bool? ?? false,
  );

  final String name;
  final McpServerEntry entry;
  // user 层自有（可删除）；内置服务器为 false
  final bool own;
}

class McpState {
  const McpState({required this.writable, required this.revision, required this.servers});

  factory McpState.fromJson(Map<String, dynamic> json) => McpState(
    writable: json['writable'] as bool? ?? false,
    revision: json['revision'] as int? ?? 0,
    servers: [
      for (final item in json['servers'] as List? ?? const [])
        if (item is Map<String, dynamic>) McpServerRecord.fromJson(item),
    ],
  );

  final bool writable;
  final int revision;
  final List<McpServerRecord> servers;
}

class McpRunningServer {
  const McpRunningServer({
    required this.name,
    required this.configured,
    required this.state,
    this.toolCount,
    this.lastError,
    this.reason,
  });

  factory McpRunningServer.fromJson(Map<String, dynamic> json) {
    final status = json['status'] is Map ? json['status'] as Map<String, dynamic> : const <String, dynamic>{};
    return McpRunningServer(
      name: json['name'] as String,
      configured: json['configured'] as bool? ?? false,
      state: status['state'] as String? ?? 'closed',
      toolCount: status['toolCount'] as int?,
      lastError: status['lastError'] as String?,
      reason: status['reason'] as String?,
    );
  }

  final String name;
  final bool configured;
  final String state;
  final int? toolCount;
  final String? lastError;
  final String? reason;
}

class McpProbeResult {
  const McpProbeResult({
    required this.ok,
    this.stage,
    this.serverName,
    this.serverVersion,
    this.toolNames = const [],
    this.truncated = false,
    this.message,
    required this.durationMs,
    this.closeConfirmed = true,
    this.cleanupError,
  });

  factory McpProbeResult.fromJson(Map<String, dynamic> json) {
    final info = json['serverInfo'] is Map ? json['serverInfo'] as Map<String, dynamic> : null;
    return McpProbeResult(
      ok: json['ok'] as bool? ?? false,
      stage: json['stage'] as String?,
      serverName: info?['name'] as String?,
      serverVersion: info?['version'] as String?,
      toolNames: [
        for (final item in json['toolNames'] as List? ?? const [])
          if (item is String) item,
      ],
      truncated: json['truncated'] as bool? ?? false,
      message: json['message'] as String?,
      durationMs: (json['durationMs'] as num?)?.toInt() ?? 0,
      closeConfirmed: json['closeConfirmed'] as bool? ?? true,
      cleanupError: json['cleanupError'] as String?,
    );
  }

  final bool ok;
  final String? stage;
  final String? serverName;
  final String? serverVersion;
  final List<String> toolNames;
  final bool truncated;
  final String? message;
  final int durationMs;
  final bool closeConfirmed;
  final String? cleanupError;
}

class SkillInfo {
  const SkillInfo({
    required this.name,
    required this.description,
    this.whenToUse,
    this.path,
    required this.modelInvocable,
  });

  factory SkillInfo.fromJson(Map<String, dynamic> json) => SkillInfo(
    name: json['name'] as String,
    description: json['description'] as String? ?? '',
    whenToUse: json['whenToUse'] as String?,
    path: json['path'] as String?,
    modelInvocable: json['modelInvocable'] as bool? ?? true,
  );

  final String name;
  final String description;
  final String? whenToUse;
  final String? path;
  final bool modelInvocable;
}
