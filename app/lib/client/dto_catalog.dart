// 纯 Dart DTO：Agent 目录——/api/agents/state 的 catalog 条目、安装进度、用户 Agent 表与 kind 常量；镜像 server 端响应形状，不 import Flutter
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
    this.attachments = true,
    this.models,
    this.defaultModel,
    this.defaultPermissionMode,
    this.defaultEffort,
    this.version,
    this.path,
    this.source,
    this.deviceId,
  });

  factory CatalogItem.fromJson(Map<String, dynamic> json) => CatalogItem(
    id: json['id'] as String,
    kind: json['kind'] as String,
    label: json['label'] as String,
    available: json['available'] as bool,
    permissionModes: (json['permissionModes'] as List).cast<String>(),
    efforts: (json['efforts'] as List?)?.cast<String>() ?? const [],
    installable: json['installable'] as bool? ?? false,
    attachments: json['attachments'] as bool? ?? true,
    models: json['models'] == null ? null : (json['models'] as List).cast<String>(),
    defaultModel: json['defaultModel'] as String?,
    defaultPermissionMode: json['defaultPermissionMode'] as String?,
    defaultEffort: json['defaultEffort'] as String?,
    version: json['version'] as String?,
    path: json['path'] as String?,
    source: json['source'] as String?,
    deviceId: json['deviceId'] as String?,
  );

  final String id;
  final String kind;
  final String label;
  final bool available;

  // 服务端有钉版本 npm 一键安装通道（claude-code / codex）
  final bool installable;
  // 服务端 kind 表的附件支持能力位（默认 true 兼容缺字段的测试夹具）
  final bool attachments;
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
  // 远端设备上的目录项带设备 id（本机为空）：新建对话按主机筛 Agent、设置页按它判只读
  final String? deviceId;
}

// 镜像 GET /api/agents/install/status：stage 为 idle/starting/output/retrying/complete/failed
class AgentInstallStatus {
  const AgentInstallStatus({
    required this.agentId,
    required this.running,
    required this.stage,
    required this.lines,
    this.result,
  });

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

// 镜像 server/src/agents/kinds.ts PERMISSION_MODES，设置页新建 Agent 时没有目录项可查（类型名的展示文案在 ui/agents/agent_labels.dart）

const permissionModesByKind = {
  'claude-code': ['default', 'acceptEdits', 'plan', 'bypassPermissions'],
  'workbuddy': ['default', 'acceptEdits', 'plan', 'bypassPermissions'],
  'codex': ['read-only', 'auto', 'full-access'],
  'acp': <String>[],
};

// 镜像 server/src/agents/kinds.ts EFFORT_LEVELS，设置页新建 Agent 默认值下拉用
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

/// 按 id 取条目
extension AgentEntries on List<AgentEntry> {
  AgentEntry? byId(String? id) => id == null ? null : where((item) => item.id == id).firstOrNull;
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
