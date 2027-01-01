// 外部 Agent 侧的 HTTP 接口（/api/agents/*，附件在 attachment_api.dart）：路由字符串只出现在 client 的 *_api.dart 里，
// 状态层与界面只调函数。可选配置项的三态（不传 = 不改、空串 = 清除）在这里落成请求体。
import 'api.dart';
import 'dto.dart';
import 'dto_memory.dart';
import 'dto_native.dart';

// —— 目录快照 ——

/// 原始 JSON：调用方按内容比对决定要不要换状态实例
Future<Map<String, dynamic>> fetchAgentsStateJson() =>
    getJson('/api/agents/state');

// —— Agent 目录与安装 ——

Future<AgentDirectory> fetchAgentDirectory() async =>
    AgentDirectory.fromJson(await getJson('/api/agents/directory'));

Future<void> saveAgentEntry(Map<String, dynamic> entry) =>
    postJson('/api/agents/directory/save', entry);

Future<void> removeAgentEntry(String id) =>
    postJson('/api/agents/directory/remove', {'id': id});

Future<List<AgentModel>> fetchAgentModels(String agentId) async {
  final map = await postJson('/api/agents/models', {'agentId': agentId});
  return (map['models'] as List)
      .cast<Map<String, dynamic>>()
      .map(AgentModel.fromJson)
      .toList();
}

Future<void> startAgentInstall(String agentId) =>
    postJson('/api/agents/install/start', {'agentId': agentId});

Future<AgentInstallStatus> fetchAgentInstallStatus(
  String agentId,
) async => AgentInstallStatus.fromJson(
  await getJson(
    '/api/agents/install/status?agentId=${Uri.encodeQueryComponent(agentId)}',
  ),
);

// —— 机器人（工作区） ——

Future<WorkspaceRecord> addWorkspace(String path, {String? deviceId}) async =>
    WorkspaceRecord.fromJson(
      (await postJson('/api/agents/workspace/add', {
            'path': path,
            'deviceId': ?deviceId,
          }))['workspace']
          as Map<String, dynamic>,
    );

Future<WorkspaceRecord> updateWorkspace(
  String id, {
  String? name,
  bool? pinned,
  String? avatarIcon,
  String? avatarColor,
}) async {
  final map = await postJson('/api/agents/workspace/update', {
    'id': id,
    'name': ?name,
    'pinned': ?pinned,
    'avatarIcon': ?avatarIcon,
    'avatarColor': ?avatarColor,
  });
  return WorkspaceRecord.fromJson(map['workspace'] as Map<String, dynamic>);
}

Future<void> removeWorkspace(String id) =>
    postJson('/api/agents/workspace/remove', {'id': id});

Future<BotMemory> fetchWorkspaceMemory(String id) async => BotMemory.fromJson(
  (await getJson(
        '/api/agents/workspace/memory?id=${Uri.encodeQueryComponent(id)}',
      ))['memory']
      as Map<String, dynamic>,
);

Future<BotMemory> writeWorkspaceMemory(String id, String content) async =>
    BotMemory.fromJson(
      (await postJson('/api/agents/workspace/memory/write', {
            'id': id,
            'content': content,
          }))['memory']
          as Map<String, dynamic>,
    );

// —— 对话 ——

Future<ConversationRecord> createConversation({
  required String workspaceId,
  required String agentId,
  String? model,
  String? permissionMode,
  String? effort,
}) async {
  final map = await postJson('/api/agents/conversation/create', {
    'workspaceId': workspaceId,
    'agentId': agentId,
    'model': ?model,
    'permissionMode': ?permissionMode,
    'effort': ?effort,
  });
  return ConversationRecord.fromJson(
    map['conversation'] as Map<String, dynamic>,
  );
}

Future<void> configureConversation(
  String conversationId, {
  String? model,
  String? permissionMode,
  String? effort,
}) => postJson('/api/agents/conversation/configure', {
  'conversationId': conversationId,
  'model': ?model,
  'permissionMode': ?permissionMode,
  'effort': ?effort,
});

Future<void> renameConversation(String conversationId, String title) =>
    postJson('/api/agents/conversation/rename', {
      'conversationId': conversationId,
      'title': title,
    });

Future<void> pinConversation(String conversationId, bool pinned) => postJson(
  '/api/agents/conversation/pin',
  {'conversationId': conversationId, 'pinned': pinned},
);

// 软删：7 天内可经 restoreConversation 撤销，到期由服务端硬删
Future<void> deleteConversation(String conversationId) => postJson(
  '/api/agents/conversation/delete',
  {'conversationId': conversationId},
);

Future<void> restoreConversation(String conversationId) => postJson(
  '/api/agents/conversation/restore',
  {'conversationId': conversationId},
);

Future<ConversationRecord> markConversationSeen(String conversationId) async {
  final map = await postJson('/api/agents/conversation/markSeen', {
    'conversationId': conversationId,
  });
  return ConversationRecord.fromJson(
    map['conversation'] as Map<String, dynamic>,
  );
}

/// 落盘转录快照（详情与导出用）：原始 JSON，交给导出器渲染
Future<Map<String, dynamic>> fetchConversationSnapshot(
  String conversationId,
) => getJson(
  '/api/agents/conversation?conversationId=${Uri.encodeQueryComponent(conversationId)}',
);

/// 当前工作区尚未导入的 Claude Code 原生历史会话
Future<List<NativeClaudeSession>> fetchNativeClaudeSessions(
  String workspaceId,
) async {
  final map = await postJson('/api/agents/native-sessions/list', {
    'workspaceId': workspaceId,
  });
  return ((map['sessions'] as List?) ?? const [])
      .whereType<Map<String, dynamic>>()
      .map(NativeClaudeSession.fromJson)
      .toList();
}

/// 把原生会话物化进 fleet 存储；服务端按 sessionId 去重，重复点击返回已有对话
Future<ConversationRecord> importNativeClaudeSession({
  required String workspaceId,
  required String sessionId,
}) async {
  final map = await postJson('/api/agents/native-sessions/import', {
    'workspaceId': workspaceId,
    'sessionId': sessionId,
  });
  return ConversationRecord.fromJson(
    map['conversation'] as Map<String, dynamic>,
  );
}

String conversationStreamPath(String conversationId) =>
    '/api/agents/events?conversationId=${Uri.encodeQueryComponent(conversationId)}';

Future<void> promptConversation(
  String conversationId,
  String text, {
  List<String> attachmentIds = const [],
}) => postJson('/api/agents/conversation/prompt', {
  'conversationId': conversationId,
  'text': text,
  if (attachmentIds.isNotEmpty) 'attachmentIds': attachmentIds,
});

Future<void> respondToRequest(
  String conversationId,
  String requestId,
  Map<String, dynamic> decision,
) => postJson('/api/agents/conversation/respond', {
  'conversationId': conversationId,
  'requestId': requestId,
  'decision': decision,
});

Future<void> cancelConversation(String conversationId) => postJson(
  '/api/agents/conversation/cancel',
  {'conversationId': conversationId},
);

Future<void> clearConversationQueue(String conversationId) => postJson(
  '/api/agents/conversation/clearQueue',
  {'conversationId': conversationId},
);
