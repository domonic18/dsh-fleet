// 纯 Dart DTO：DSH 会话与模型目录（镜像 /api/dsh 响应形状）
class SessionSummary {
  const SessionSummary({required this.sessionId, this.cwd, this.title, this.pinned});

  factory SessionSummary.fromJson(Map<String, dynamic> json) => SessionSummary(
    sessionId: json['sessionId'] as String,
    cwd: json['cwd'] as String?,
    title: json['title'] as String?,
    pinned: json['pinned'] as bool?,
  );

  final String sessionId;
  final String? cwd;
  // 引擎 session/list 的 projections.values.title；未命名时缺省，列表回落短 id
  final String? title;
  final bool? pinned;
}

/// 本机 dsh 命令的版本 / PATH 解析路径 / 安装来源；与引擎是否启动无关，探测不到的项缺省
class EngineInfo {
  const EngineInfo({this.version, this.path, this.source});

  factory EngineInfo.fromJson(Map<String, dynamic> json) =>
      EngineInfo(version: json['version'] as String?, path: json['path'] as String?, source: json['source'] as String?);

  final String? version;
  final String? path;
  final String? source;
}

class DshState {
  const DshState({required this.engine, required this.sessions, required this.source, this.engineInfo});

  factory DshState.fromJson(Map<String, dynamic> json) => DshState(
    engine: json['engine'] as String,
    sessions: (json['sessions'] as List).map((item) => SessionSummary.fromJson(item as Map<String, dynamic>)).toList(),
    source: json['source'] as String,
    engineInfo: json['engineInfo'] == null ? null : EngineInfo.fromJson(json['engineInfo'] as Map<String, dynamic>),
  );

  final String engine;
  final List<SessionSummary> sessions;
  final String source;
  final EngineInfo? engineInfo;
}

class DshPermissionOption {
  const DshPermissionOption({required this.value, required this.name, this.description});

  factory DshPermissionOption.fromJson(Map<String, dynamic> json) => DshPermissionOption(
    value: json['value'] as String,
    name: json['name'] is String && (json['name'] as String).isNotEmpty
        ? json['name'] as String
        : json['value'] as String,
    description: json['description'] as String?,
  );

  final String value;
  final String name;
  final String? description;
}

class DshPermissionCatalog {
  const DshPermissionCatalog({required this.options, required this.defaultPreset});

  factory DshPermissionCatalog.fromJson(Map<String, dynamic> json) => DshPermissionCatalog(
    options: (json['options'] as List? ?? const [])
        .whereType<Map<String, dynamic>>()
        .map(DshPermissionOption.fromJson)
        .toList(),
    defaultPreset: json['defaultPreset'] as String? ?? '',
  );

  final List<DshPermissionOption> options;
  final String defaultPreset;
}

class DshModelRef {
  const DshModelRef({required this.provider, required this.model, this.reasoningEffort});

  factory DshModelRef.fromJson(Map<String, dynamic> json) => DshModelRef(
    provider: json['provider'] as String,
    model: json['model'] as String,
    reasoningEffort: json['reasoningEffort'] as String?,
  );

  final String provider;
  final String model;
  final String? reasoningEffort;

  @override
  bool operator ==(Object other) =>
      other is DshModelRef &&
      other.provider == provider &&
      other.model == model &&
      other.reasoningEffort == reasoningEffort;

  @override
  int get hashCode => Object.hash(provider, model, reasoningEffort);
}

class DshEffort {
  const DshEffort({required this.id, this.name});

  factory DshEffort.fromJson(Map<String, dynamic> json) =>
      DshEffort(id: json['id'] as String, name: json['name'] as String?);

  final String id;
  final String? name;
}

class ModelOption {
  const ModelOption({required this.id, required this.name, this.efforts = const [], this.defaultEffort});

  factory ModelOption.fromJson(Map<String, dynamic> json) {
    final reasoning = json['reasoning'];
    final efforts = reasoning is Map<String, dynamic> && reasoning['efforts'] is List
        ? (reasoning['efforts'] as List).whereType<Map<String, dynamic>>().map(DshEffort.fromJson).toList()
        : const <DshEffort>[];
    return ModelOption(
      id: json['id'] as String,
      name: json['name'] as String,
      efforts: efforts,
      defaultEffort: reasoning is Map<String, dynamic> ? reasoning['defaultEffort'] as String? : null,
    );
  }

  final String id;
  final String name;
  final List<DshEffort> efforts;
  final String? defaultEffort;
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

/// 按 sessionId 取会话
extension SessionSummaries on List<SessionSummary> {
  SessionSummary? byId(String? sessionId) =>
      sessionId == null ? null : where((item) => item.sessionId == sessionId).firstOrNull;
}
