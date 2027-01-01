// DSH 引擎侧的全部 HTTP 接口（/api/dsh/*）：会话、模型与权限目录、技能、MCP
import 'api.dart';
import 'dto.dart';
import 'dto_mcp.dart';

// —— 引擎状态与会话目录 ——

Future<DshState> fetchDshState() async => DshState.fromJson(await getJson('/api/dsh/state'));

Future<SessionSummary> createDshSession({String? cwd}) async {
  final map = await postJson('/api/dsh/session/create', {if (cwd != null && cwd.isNotEmpty) 'cwd': cwd});
  return SessionSummary.fromJson(map['session'] as Map<String, dynamic>);
}

Future<ModelsCatalog> fetchDshModels() async =>
    ModelsCatalog.fromJson((await getJson('/api/dsh/models'))['catalog'] as Map<String, dynamic>);

Future<DshPermissionCatalog> fetchDshPermissions() async =>
    DshPermissionCatalog.fromJson((await getJson('/api/dsh/permissions'))['catalog'] as Map<String, dynamic>);

/// 技能按会话可见（会话决定技能来源目录），按名称排序
Future<List<SkillInfo>> fetchDshSkills(String sessionId) async {
  final map = await getJson('/api/dsh/skills?sessionId=${Uri.encodeQueryComponent(sessionId)}');
  return [
    for (final item in map['skills'] as List? ?? const [])
      if (item is Map<String, dynamic>) SkillInfo.fromJson(item),
  ]..sort((a, b) => a.name.compareTo(b.name));
}

Future<void> selectDshModel(String sessionId, DshModelRef selection) => postJson('/api/dsh/selectModel', {
  'sessionId': sessionId,
  'provider': selection.provider,
  'model': selection.model,
  if (selection.reasoningEffort != null && selection.reasoningEffort!.isNotEmpty)
    'reasoningEffort': selection.reasoningEffort,
});

// 行内管理走宿主 RPC（归档 = dsh-Go 的删除语义，可撤销）
Future<void> renameDshSession(String sessionId, String title) =>
    postJson('/api/dsh/session/rename', {'sessionId': sessionId, 'title': title});

Future<void> pinDshSession(String sessionId, bool pinned) =>
    postJson('/api/dsh/session/pin', {'sessionId': sessionId, 'pinned': pinned});

Future<void> archiveDshSession(String sessionId) => postJson('/api/dsh/session/archive', {'sessionId': sessionId});

Future<void> unarchiveDshSession(String sessionId) => postJson('/api/dsh/session/unarchive', {'sessionId': sessionId});

// —— 单个会话 ——

String dshStreamPath(String sessionId) => '/api/dsh/events?sessionId=${Uri.encodeQueryComponent(sessionId)}';

Future<void> promptDshSession(String sessionId, String text) =>
    postJson('/api/dsh/prompt', {'sessionId': sessionId, 'text': text});

Future<void> cancelDshSession(String sessionId) => postJson('/api/dsh/cancel', {'sessionId': sessionId});

Future<void> setDshPermission(String sessionId, String preset) =>
    postJson('/api/dsh/permission', {'sessionId': sessionId, 'preset': preset});

Future<void> removeDshQueuedItem(String sessionId, String itemId) =>
    postJson('/api/dsh/queue/remove', {'sessionId': sessionId, 'itemId': itemId});

// —— MCP ——

const mcpStreamPath = '/api/dsh/mcp/events';

Future<McpState> fetchMcpState() async => McpState.fromJson(await getJson('/api/dsh/mcp'));

Future<McpState> saveMcpServer(String name, McpServerEntry entry, int expectedRevision) async => McpState.fromJson(
  await postJson('/api/dsh/mcp/save', {'name': name, 'entry': entry.toPayload(), 'expectedRevision': expectedRevision}),
);

Future<McpState> setMcpServerEnabled(String name, bool enabled, int expectedRevision) async => McpState.fromJson(
  await postJson('/api/dsh/mcp/enabled', {'name': name, 'enabled': enabled, 'expectedRevision': expectedRevision}),
);

Future<McpState> deleteMcpServer(String name, int expectedRevision) async =>
    McpState.fromJson(await postJson('/api/dsh/mcp/delete', {'name': name, 'expectedRevision': expectedRevision}));

Future<McpProbeResult> probeMcpServer(String name) async =>
    McpProbeResult.fromJson((await postJson('/api/dsh/mcp/probe', {'name': name}))['probe'] as Map<String, dynamic>);

Future<void> restartMcpServer(String name) => postJson('/api/dsh/mcp/restart', {'name': name});
