// 时间线的值类型：条目种类 / 状态枚举、条目与条目包装（timeline.dart 的 Timeline 消费它们）
import '../client/dto.dart';
import '../client/text_sanitize.dart';
import '../client/turn_usage.dart';

/// 条目种类（镜像服务端 TimelineItem.kind；线格式缺失或未知的值按 notice 兜底）
enum ItemKind {
  assistant,
  reasoning,
  tool,
  approval,
  question,
  notice,
  error;

  static ItemKind parse(dynamic raw) =>
      raw is String ? values.firstWhere((kind) => kind.name == raw, orElse: () => ItemKind.notice) : ItemKind.notice;

  /// 需要用户应答的条目（审批 / 提问）
  bool get isRequest => this == ItemKind.approval || this == ItemKind.question;

  /// 回合结束后折进摘要卡的过程条目
  bool get isProcess => this == ItemKind.reasoning || this == ItemKind.tool || isRequest;
}

/// 条目状态（镜像服务端 ItemStatus，另有 DSH 侧用到的 error；未知的线格式值记 unknown，不冒充进行中）
enum ItemStatus {
  running,
  pending,
  done,
  failed,
  error,
  cancelled,
  interrupted,
  resolved,
  answered,
  unknown;

  /// 缺失 / 空串按 running（与线格式缺省一致）
  static ItemStatus parse(dynamic raw) => raw is String && raw.isNotEmpty
      ? values.firstWhere((status) => status.name == raw, orElse: () => ItemStatus.unknown)
      : ItemStatus.running;

  bool get isFailure => this == ItemStatus.failed || this == ItemStatus.error;
}

/// 回合收尾状态（镜像服务端 TurnStatus，另有 DSH 侧用到的 interrupted）
enum TurnStatus {
  ok,
  error,
  cancelled,
  interrupted;

  static TurnStatus parse(dynamic raw) =>
      raw is String ? values.firstWhere((status) => status.name == raw, orElse: () => TurnStatus.ok) : TurnStatus.ok;
}

/// 类型化收尾补丁：非线格式来源（DSH 宿主事件）直接用它，不必拼线格式 patch
class ItemPatch {
  const ItemPatch({this.status, this.text, this.output, this.diff, this.decisionLabel});

  final ItemStatus? status;
  final String? text;
  final String? output;
  final DiffInfo? diff;
  final String? decisionLabel;
}

// 事件记录落库/广播带 ISO 时间串；解析失败返回 null（旧数据或测试缺省）
DateTime? parseEventTime(dynamic raw) {
  if (raw is! String || raw.isEmpty) return null;
  return DateTime.tryParse(raw)?.toLocal();
}

class DiffInfo {
  const DiffInfo({required this.path, required this.oldText, required this.newText});

  final String path;
  final String oldText;
  final String newText;

  static DiffInfo? fromJson(dynamic raw) {
    if (raw is! Map<String, dynamic>) return null;
    final path = raw['path'];
    if (path is! String) return null;
    String text(String key) => raw[key] is String ? raw[key] as String : '';
    return DiffInfo(path: path, oldText: text('oldText'), newText: text('newText'));
  }

  DiffInfo redacted() => DiffInfo(path: path, oldText: redactSecrets(oldText), newText: redactSecrets(newText));
}

/// 用户消息的 IM 出处（镜像服务端 UserMessageOriginDetail）：通道、发送者、会话与平台消息 id
class MessageOrigin {
  const MessageOrigin({
    required this.channel,
    required this.senderId,
    required this.chatId,
    required this.messageId,
    this.senderName,
  });

  final String channel;
  final String senderId;
  final String chatId;
  final String messageId;
  final String? senderName;

  static MessageOrigin? fromJson(dynamic raw) {
    if (raw is! Map<String, dynamic>) return null;
    final channel = raw['channel'];
    final senderId = raw['senderId'];
    final chatId = raw['chatId'];
    final messageId = raw['messageId'];
    if (channel is! String || senderId is! String || chatId is! String || messageId is! String) return null;
    final senderName = raw['senderName'];
    return MessageOrigin(
      channel: channel,
      senderId: senderId,
      chatId: chatId,
      messageId: messageId,
      senderName: senderName is String ? senderName : null,
    );
  }
}

/// IM 通道 id 的显示名：设置页的通道列表给出正式 label，这里是时间线与导出里的兜底
String imChannelLabel(String channel) => switch (channel) {
  'feishu' => '飞书',
  _ => channel,
};

class TimelineItem {
  TimelineItem({required this.itemId, required this.kind, required this.status});

  final String itemId;
  final ItemKind kind;
  ItemStatus status;
  bool finished = false;
  String? text;
  String? title;
  String? detail;
  String? toolName;
  String? input;
  DiffInfo? diff;
  String? requestId;
  List<Map<String, dynamic>>? options;
  List<Map<String, dynamic>>? questions;
  String? output;
  Map<String, dynamic>? decision;
  Map<String, dynamic>? answers;
  Map<String, dynamic>? resolvedBy;
  int? exitCode;

  /// 条目元数据的唯一写入口：正文、标题、工具输入输出与 diff 在这里统一清洗（秘钥打码，输出另剥终端控制序列）
  void patch(String key, dynamic value) {
    switch (key) {
      case 'text':
        text = redactSecrets(value as String);
      case 'title':
        title = redactSecrets(value as String);
      case 'detail':
        detail = redactSecrets(value as String);
      case 'toolName':
        toolName = value as String;
      case 'input':
        input = redactSecrets(value as String);
      case 'diff':
        diff = DiffInfo.fromJson(value)?.redacted();
      case 'requestId':
        requestId = value as String;
      case 'options':
        options = (value as List).cast<Map<String, dynamic>>();
      case 'questions':
        questions = (value as List).cast<Map<String, dynamic>>();
      case 'status':
        status = ItemStatus.parse(value);
      case 'output':
        output = stripAnsi(redactSecrets(value as String));
      case 'decision':
        decision = value as Map<String, dynamic>;
      case 'answers':
        answers = value as Map<String, dynamic>;
      case 'resolvedBy':
        if (value is Map<String, dynamic>) resolvedBy = value;
      case 'exitCode':
        exitCode = value as int;
    }
  }
}

sealed class TimelineEntry {
  const TimelineEntry();
}

class UserEntry extends TimelineEntry {
  const UserEntry(this.text, {this.attachments = const [], this.origin, this.originDetail});

  final String text;
  final List<AttachmentMeta> attachments;

  /// 来源通道（镜像服务端 UserMessageOrigin：'web' | 'im'）；旧记录不带
  final String? origin;
  final MessageOrigin? originDetail;

  bool get fromIm => origin == 'im' && originDetail != null;
}

class ItemEntry extends TimelineEntry {
  const ItemEntry(this.item);

  final TimelineItem item;
}

// 客户端投影（非 META_KEYS 变更）：服务端 turn-end 事件本就落库/回放，这里记下回合边界、统计与收尾时刻
class TurnEndEntry extends TimelineEntry {
  const TurnEndEntry(this.status, {this.usage, this.endedAt});

  final TurnStatus status;
  final TurnUsage? usage;
  final DateTime? endedAt;
}
