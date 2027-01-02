// 纯 Dart DTO：镜像 server 端 /api 响应形状，不 import Flutter
// DSH 会话/模型目录 DTO 拆在 dto_dsh.dart、Agent 目录 DTO 拆在 dto_catalog.dart（单文件行数约束），此处 export 让既有 import 不必改
import 'dto_catalog.dart';
import 'text_sanitize.dart';

export 'dto_catalog.dart';
export 'dto_dsh.dart';

class WorkspaceRecord {
  const WorkspaceRecord({
    required this.id,
    required this.path,
    required this.name,
    required this.addedAt,
    this.pinned,
    this.avatarIcon,
    this.avatarColor,
    this.realPath,
    this.deviceId,
    this.deviceName,
  });

  factory WorkspaceRecord.fromJson(Map<String, dynamic> json) => WorkspaceRecord(
    id: json['id'] as String,
    path: json['path'] as String,
    name: json['name'] as String,
    addedAt: json['addedAt'] as String,
    pinned: json['pinned'] as bool?,
    avatarIcon: json['avatarIcon'] as String?,
    avatarColor: json['avatarColor'] as String?,
    realPath: json['realPath'] as String?,
    deviceId: json['deviceId'] as String?,
    deviceName: json['deviceName'] as String?,
  );

  final String id;
  final String path;
  final String name;
  final String addedAt;
  final bool? pinned;
  // 预设头像图标 id（缺省 smart_toy）与 #rrggbb 底色（缺省主题色）
  final String? avatarIcon;
  final String? avatarColor;
  // M5 远程设备：带这两个字段 = 该机器人属于远端设备（id 已含 <deviceId>: 前缀），缺省 = 本机
  final String? deviceId;
  final String? deviceName;
  // 服务端解掉符号链接后的真实路径（目录不可达时缺省）：DSH 会话按它归到机器人
  final String? realPath;
}

/// 对话状态（镜像服务端 ConversationStatus；线格式缺失或未知的值按 idle 兜底）
enum ConversationStatus {
  idle,
  running,
  error;

  static ConversationStatus parse(dynamic raw) => raw is String
      ? values.firstWhere((status) => status.name == raw, orElse: () => ConversationStatus.idle)
      : ConversationStatus.idle;

  /// 只有「是否在跑」可读的会话（DSH 会话宿主不给状态字）按运行与否折算
  static ConversationStatus ofRunning(bool running) => running ? ConversationStatus.running : ConversationStatus.idle;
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
    String? preview,
    this.queuedCount = 0,
  }) : _preview = preview; // ignore: prefer_initializing_formals — 命名参数不能私有，调用方写的还是 preview:

  factory ConversationRecord.fromJson(Map<String, dynamic> json) => ConversationRecord(
    id: json['id'] as String,
    workspaceId: json['workspaceId'] as String,
    agentId: json['agentId'] as String,
    kind: json['kind'] as String,
    title: json['title'] as String,
    createdAt: json['createdAt'] as String,
    updatedAt: json['updatedAt'] as String,
    status: ConversationStatus.parse(json['status']),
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
  final ConversationStatus status;
  final String? model;
  final String? permissionMode;
  final String? effort;
  final String? agentSessionRef;
  final String? resolvedModel;
  final bool? pinned;
  // 最近一次打开时已达的 updatedAt；缺省 = 从未标记（旧记录不算未读）
  final String? lastSeenAt;
  // 列表预览：最近一条消息（服务端在 user-message 与 turn-end 时写入）；读出时打码，与时间线同一套规则
  final String? _preview;

  String? get preview => _preview == null ? null : redactSecrets(_preview);
  // 运行中排队的后续消息数（服务端 queued 长度；回合收尾自动续跑）
  final int queuedCount;

  // 未读 = 回合在没打开对话时收尾（updatedAt 领先已读标记）；运行中不算。ISO 毫秒串同格式，字典序即时间序
  bool get unread {
    final seen = lastSeenAt;
    if (seen == null || status == ConversationStatus.running) return false;
    return seen.compareTo(updatedAt) < 0;
  }
}

/// 按 id 取记录：界面与状态层统一走这里，不再各自 where(...).firstOrNull
extension CatalogItems on List<CatalogItem> {
  CatalogItem? byId(String? id) => id == null ? null : where((item) => item.id == id).firstOrNull;
}

extension Workspaces on List<WorkspaceRecord> {
  WorkspaceRecord? byId(String? id) => id == null ? null : where((item) => item.id == id).firstOrNull;
}

extension Conversations on List<ConversationRecord> {
  ConversationRecord? byId(String? id) => id == null ? null : where((item) => item.id == id).firstOrNull;
}

// 附件元数据：镜像 user-message.attachments 与 attachment/upload 响应（服务端不下发 path/data）
class AttachmentMeta {
  const AttachmentMeta({
    required this.id,
    required this.name,
    required this.kind,
    required this.mimeType,
    required this.size,
  });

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
