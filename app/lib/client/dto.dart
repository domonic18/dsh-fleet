// 纯 Dart DTO：镜像 server 端 /api 响应形状，不 import Flutter
class WorkspaceRecord {
  const WorkspaceRecord({
    required this.id,
    required this.path,
    required this.name,
    required this.addedAt,
    this.pinned,
    this.group,
  });

  factory WorkspaceRecord.fromJson(Map<String, dynamic> json) => WorkspaceRecord(
    id: json['id'] as String,
    path: json['path'] as String,
    name: json['name'] as String,
    addedAt: json['addedAt'] as String,
    pinned: json['pinned'] as bool?,
    group: json['group'] as String?,
  );

  final String id;
  final String path;
  final String name;
  final String addedAt;
  final bool? pinned;
  final String? group;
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
    this.agentSessionRef,
    this.resolvedModel,
    this.pinned,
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
    agentSessionRef: json['agentSessionRef'] as String?,
    resolvedModel: json['resolvedModel'] as String?,
    pinned: json['pinned'] as bool?,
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
  final String? agentSessionRef;
  final String? resolvedModel;
  final bool? pinned;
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
    this.installable = false,
    this.models,
    this.defaultModel,
    this.defaultPermissionMode,
  });

  factory CatalogItem.fromJson(Map<String, dynamic> json) => CatalogItem(
    id: json['id'] as String,
    kind: json['kind'] as String,
    label: json['label'] as String,
    available: json['available'] as bool,
    permissionModes: (json['permissionModes'] as List).cast<String>(),
    installable: json['installable'] as bool? ?? false,
    models: json['models'] == null ? null : (json['models'] as List).cast<String>(),
    defaultModel: json['defaultModel'] as String?,
    defaultPermissionMode: json['defaultPermissionMode'] as String?,
  );

  final String id;
  final String kind;
  final String label;
  final bool available;

  // 服务端有钉版本 npm 一键安装通道（claude-code / codex）
  final bool installable;
  final List<String> permissionModes;
  final List<String>? models;
  final String? defaultModel;
  final String? defaultPermissionMode;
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
  );

  final List<WorkspaceRecord> workspaces;
  final List<ConversationRecord> conversations;
  final List<CatalogItem> catalog;
  final String home;
  final String? dataDir;
}

class SessionSummary {
  const SessionSummary({required this.sessionId, this.cwd});

  factory SessionSummary.fromJson(Map<String, dynamic> json) => SessionSummary(
    sessionId: json['sessionId'] as String,
    cwd: json['cwd'] as String?,
  );

  final String sessionId;
  final String? cwd;
}

class DshState {
  const DshState({required this.engine, required this.sessions, required this.source});

  factory DshState.fromJson(Map<String, dynamic> json) => DshState(
    engine: json['engine'] as String,
    sessions: (json['sessions'] as List).map((item) => SessionSummary.fromJson(item as Map<String, dynamic>)).toList(),
    source: json['source'] as String,
  );

  final String engine;
  final List<SessionSummary> sessions;
  final String source;
}

class DshModelRef {
  const DshModelRef({required this.provider, required this.model});

  factory DshModelRef.fromJson(Map<String, dynamic> json) =>
      DshModelRef(provider: json['provider'] as String, model: json['model'] as String);

  final String provider;
  final String model;
}

class ModelOption {
  const ModelOption({required this.id, required this.name});

  factory ModelOption.fromJson(Map<String, dynamic> json) =>
      ModelOption(id: json['id'] as String, name: json['name'] as String);

  final String id;
  final String name;
}

class ProviderGroup {
  const ProviderGroup({required this.id, required this.name, required this.models});

  factory ProviderGroup.fromJson(Map<String, dynamic> json) => ProviderGroup(
    id: json['id'] as String,
    name: json['name'] as String,
    models: (json['models'] as List).map((item) => ModelOption.fromJson(item as Map<String, dynamic>)).toList(),
  );

  final String id;
  final String name;
  final List<ModelOption> models;
}

class ModelsCatalog {
  const ModelsCatalog({required this.defaultRef, required this.routableProviders, required this.groups});

  // 引擎未配默认路由时 default 缺省
  factory ModelsCatalog.fromJson(Map<String, dynamic> json) => ModelsCatalog(
    defaultRef: json['default'] == null ? null : DshModelRef.fromJson(json['default'] as Map<String, dynamic>),
    routableProviders: (json['routableProviders'] as List).cast<String>(),
    groups: (json['groups'] as List).map((item) => ProviderGroup.fromJson(item as Map<String, dynamic>)).toList(),
  );

  final DshModelRef? defaultRef;
  final List<String> routableProviders;
  final List<ProviderGroup> groups;
}
