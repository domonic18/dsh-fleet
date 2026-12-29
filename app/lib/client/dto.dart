// 纯 Dart DTO：镜像 server 端 /api 响应形状，不 import Flutter
// DSH 会话/模型目录 DTO 拆在 dto_dsh.dart（单文件行数约束），此处 export 让既有 import 不必改
export 'dto_dsh.dart';

class WorkspaceRecord {
  const WorkspaceRecord({
    required this.id,
    required this.path,
    required this.name,
    required this.addedAt,
    this.pinned,
    this.group,
    this.avatarIcon,
    this.avatarColor,
  });

  factory WorkspaceRecord.fromJson(Map<String, dynamic> json) => WorkspaceRecord(
    id: json['id'] as String,
    path: json['path'] as String,
    name: json['name'] as String,
    addedAt: json['addedAt'] as String,
    pinned: json['pinned'] as bool?,
    group: json['group'] as String?,
    avatarIcon: json['avatarIcon'] as String?,
    avatarColor: json['avatarColor'] as String?,
  );

  final String id;
  final String path;
  final String name;
  final String addedAt;
  final bool? pinned;
  final String? group;
  // 预设头像图标 id（缺省 smart_toy）与 #rrggbb 底色（缺省主题色）
  final String? avatarIcon;
  final String? avatarColor;
}

class ConversationRecord {
  const ConversationRecord({
    required this.id,
    required this.workspaceId,
    required this.agentId,
    required this.kind,
    required this.title,
    required this.createdAt,
    required this.updatedAt,
    required this.status,
    this.model,
    this.permissionMode,
    this.effort,
    this.agentSessionRef,
    this.resolvedModel,
    this.pinned,
    this.lastSeenAt,
    this.preview,
    this.queuedCount = 0,
  });

  factory ConversationRecord.fromJson(Map<String, dynamic> json) => ConversationRecord(
    id: json['id'] as String,
    workspaceId: json['workspaceId'] as String,
    agentId: json['agentId'] as String,
    kind: json['kind'] as String,
    title: json['title'] as String,
    createdAt: json['createdAt'] as String,
    updatedAt: json['updatedAt'] as String,
    status: json['status'] as String,
    model: json['model'] as String?,
    permissionMode: json['permissionMode'] as String?,
    effort: json['effort'] as String?,
    agentSessionRef: json['agentSessionRef'] as String?,
    resolvedModel: json['resolvedModel'] as String?,
    pinned: json['pinned'] as bool?,
    lastSeenAt: json['lastSeenAt'] as String?,
    preview: json['preview'] as String?,
    queuedCount: (json['queued'] as List?)?.length ?? 0,
  );

  final String id;
  final String workspaceId;
  final String agentId;
  final String kind;
  final String title;
  final String createdAt;
  final String updatedAt;
  final String status;
  final String? model;
  final String? permissionMode;
  final String? effort;
  final String? agentSessionRef;
  final String? resolvedModel;
  final bool? pinned;
  // 最近一次打开时已达的 updatedAt；缺省 = 从未标记（旧记录不算未读）
  final String? lastSeenAt;
  // 列表预览：最近一条消息（服务端在 user-message 与 turn-end 时写入）
  final String? preview;
  // 运行中排队的后续消息数（服务端 queued 长度；回合收尾自动续跑）
  final int queuedCount;

  // 未读 = 回合在没打开对话时收尾（updatedAt 领先已读标记）；运行中不算。ISO 毫秒串同格式，字典序即时间序
  bool get unread {
    final seen = lastSeenAt;
    if (seen == null || status == 'running') return false;
    return seen.compareTo(updatedAt) < 0;
  }
}

class AgentModel {
  const AgentModel({required this.id, this.label});

  factory AgentModel.fromJson(Map<String, dynamic> json) =>
      AgentModel(id: json['id'] as String, label: json['label'] as String?);

  final String id;
  final String? label;
}

class CatalogItem {
  const CatalogItem({
    required this.id,
    required this.kind,
    required this.label,
    required this.available,
    required this.permissionModes,
    this.efforts = const [],
    this.installable = false,
    this.models,
    this.defaultModel,
    this.defaultPermissionMode,
    this.defaultEffort,
    this.version,
    this.path,
    this.source,
  });

  factory CatalogItem.fromJson(Map<String, dynamic> json) => CatalogItem(
    id: json['id'] as String,
    kind: json['kind'] as String,
    label: json['label'] as String,
    available: json['available'] as bool,
    permissionModes: (json['permissionModes'] as List).cast<String>(),
    efforts: (json['efforts'] as List?)?.cast<String>() ?? const [],
    installable: json['installable'] as bool? ?? false,
    models: json['models'] == null ? null : (json['models'] as List).cast<String>(),
    defaultModel: json['defaultModel'] as String?,
    defaultPermissionMode: json['defaultPermissionMode'] as String?,
    defaultEffort: json['defaultEffort'] as String?,
    version: json['version'] as String?,
    path: json['path'] as String?,
    source: json['source'] as String?,
  );

  final String id;
  final String kind;
  final String label;
  final bool available;

  // 服务端有钉版本 npm 一键安装通道（claude-code / codex）
  final bool installable;
  final List<String> permissionModes;
  final List<String> efforts;
  final List<String>? models;
  final String? defaultModel;
  final String? defaultPermissionMode;
  final String? defaultEffort;
  // 服务端 `<command> --version` 探测结果（只有 claude-code / codex 可用条目才有）
  final String? version;
  // 服务端在 PATH 上解析出的绝对路径（可用条目才有）与按路径推断的安装来源（Homebrew / npm）
  final String? path;
  final String? source;
}

// 镜像 GET /api/agents/install/status：stage 为 idle/starting/output/retrying/complete/failed
class AgentInstallStatus {
  const AgentInstallStatus({required this.agentId, required this.running, required this.stage, required this.lines, this.result});

  factory AgentInstallStatus.fromJson(Map<String, dynamic> json) => AgentInstallStatus(
    agentId: json['agentId'] as String,
    running: json['running'] as bool,
    stage: json['stage'] as String,
    lines: (json['lines'] as List).cast<String>(),
    result: json['result'] == null ? null : AgentInstallResult.fromJson(json['result'] as Map<String, dynamic>),
  );

  final String agentId;
  final bool running;
  final String stage;
  final List<String> lines;
  final AgentInstallResult? result;
}

class AgentInstallResult {
  const AgentInstallResult({required this.ok, this.error});

  factory AgentInstallResult.fromJson(Map<String, dynamic> json) =>
      AgentInstallResult(ok: json['ok'] as bool, error: json['error'] as String?);

  final bool ok;
  final String? error;
}

// ACP 驱动不消费 model 与权限模式，相关 UI 一律隐藏
const acpKind = 'acp';

// 附件元数据：镜像 user-message.attachments 与 attachment/upload 响应（服务端不下发 path/data）
class AttachmentMeta {
  const AttachmentMeta({required this.id, required this.name, required this.kind, required this.mimeType, required this.size});

  factory AttachmentMeta.fromJson(Map<String, dynamic> json) => AttachmentMeta(
    id: json['id'] as String,
    name: json['name'] as String,
    kind: json['kind'] as String,
    mimeType: json['mimeType'] as String,
    size: json['size'] as int,
  );

  static List<AttachmentMeta> listFrom(dynamic raw) =>
      raw is List ? raw.whereType<Map<String, dynamic>>().map(AttachmentMeta.fromJson).toList() : const [];

  final String id;
  final String name;
  final String kind;
  final String mimeType;
  final int size;

  bool get isImage => kind == 'image';

  String get sizeLabel {
    if (size < 1024) return '$size B';
    if (size < 1024 * 1024) return '${(size / 1024).toStringAsFixed(1)} KB';
    return '${(size / 1024 / 1024).toStringAsFixed(1)} MB';
  }
}

// 镜像 server config.ts AGENT_KINDS / PERMISSION_MODES，设置页新建 Agent 时没有目录项可查
const agentKindLabels = {'claude-code': 'Claude Code', 'codex': 'Codex', 'workbuddy': 'WorkBuddy', 'acp': 'ACP'};

const permissionModesByKind = {
  'claude-code': ['default', 'acceptEdits', 'plan', 'bypassPermissions'],
  'workbuddy': ['default', 'acceptEdits', 'plan', 'bypassPermissions'],
  'codex': ['read-only', 'auto', 'full-access'],
  'acp': <String>[],
};

// 镜像 server config.ts EFFORT_LEVELS，设置页新建 Agent 默认值下拉用
const effortLevelsByKind = {
  'claude-code': ['low', 'medium', 'high', 'xhigh', 'max'],
  'workbuddy': <String>[],
  'codex': ['minimal', 'low', 'medium', 'high', 'xhigh'],
  'acp': <String>[],
};

// 目录条目：内置 + FLEET_AGENTS_CONFIG + 设置页写入的合成结果（server normalizeAgents）
class AgentEntry {
  const AgentEntry({
    required this.id,
    required this.kind,
    required this.label,
    required this.command,
    required this.args,
    required this.preset,
    this.models,
    this.defaultModel,
    this.defaultPermissionMode,
    this.defaultEffort,
  });

  factory AgentEntry.fromJson(Map<String, dynamic> json) => AgentEntry(
    id: json['id'] as String,
    kind: json['kind'] as String,
    label: json['label'] as String,
    command: json['command'] as String,
    args: (json['args'] as List).cast<String>(),
    preset: json['preset'] as bool,
    models: json['models'] == null ? null : (json['models'] as List).cast<String>(),
    defaultModel: json['defaultModel'] as String?,
    defaultPermissionMode: json['defaultPermissionMode'] as String?,
    defaultEffort: json['defaultEffort'] as String?,
  );

  final String id;
  final String kind;
  final String label;
  final String command;
  final List<String> args;
  final bool preset;
  final List<String>? models;
  final String? defaultModel;
  final String? defaultPermissionMode;
  final String? defaultEffort;
}

class AgentDirectory {
  const AgentDirectory({required this.agents, required this.userIds, required this.builtinIds});

  factory AgentDirectory.fromJson(Map<String, dynamic> json) => AgentDirectory(
    agents: (json['agents'] as List).map((item) => AgentEntry.fromJson(item as Map<String, dynamic>)).toList(),
    userIds: (json['userIds'] as List).cast<String>(),
    builtinIds: (json['builtinIds'] as List).cast<String>(),
  );

  final List<AgentEntry> agents;
  final List<String> userIds;
  final List<String> builtinIds;
}

class AgentsState {
  const AgentsState({
    required this.workspaces,
    required this.conversations,
    required this.catalog,
    required this.home,
    this.dataDir,
    this.pendingRequests = const {},
  });

  factory AgentsState.fromJson(Map<String, dynamic> json) => AgentsState(
    workspaces: (json['workspaces'] as List)
        .map((item) => WorkspaceRecord.fromJson(item as Map<String, dynamic>))
        .toList(),
    conversations: (json['conversations'] as List)
        .map((item) => ConversationRecord.fromJson(item as Map<String, dynamic>))
        .toList(),
    catalog: (json['catalog'] as List).map((item) => CatalogItem.fromJson(item as Map<String, dynamic>)).toList(),
    home: json['home'] as String,
    dataDir: json['dataDir'] as String?,
    pendingRequests: (json['pendingRequests'] as Map<String, dynamic>?)?.cast<String, int>() ?? const {},
  );

  final List<WorkspaceRecord> workspaces;
  final List<ConversationRecord> conversations;
  final List<CatalogItem> catalog;
  final String home;
  final String? dataDir;
  // 对话 id → 待应答的审批/提问数（只有运行中的对话会有）
  final Map<String, int> pendingRequests;

  // markSeen 回写用：只换一条记录，其余字段原样
  AgentsState replaceConversation(ConversationRecord record) => AgentsState(
    workspaces: workspaces,
    conversations: [
      for (final item in conversations)
        if (item.id == record.id) record else item,
    ],
    catalog: catalog,
    home: home,
    dataDir: dataDir,
    pendingRequests: pendingRequests,
  );
}
