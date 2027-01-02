/// M6 IM 通道 DTO（`GET /api/im/channels`、`/api/im/bindings`、飞书扫码注册）。
/// 状态里不含密钥：密钥只住在服务端 lark-cli 的 `fleet-<appId>` profile 里
library;

enum ImChannelState { unconfigured, connecting, online, error, unknown }

ImChannelState imChannelStateOf(String? raw) => switch (raw) {
  'unconfigured' => ImChannelState.unconfigured,
  'connecting' => ImChannelState.connecting,
  'online' => ImChannelState.online,
  'error' => ImChannelState.error,
  _ => ImChannelState.unknown,
};

class ImChannel {
  const ImChannel({
    required this.id,
    required this.label,
    required this.state,
    this.detail,
    this.ownerId,
    this.ownerName,
    this.botName,
  });

  factory ImChannel.fromJson(Map<String, dynamic> json) => ImChannel(
    id: json['id'] as String,
    label: json['label'] as String,
    state: imChannelStateOf(json['state'] as String?),
    detail: json['detail'] as String?,
    ownerId: json['ownerId'] as String?,
    ownerName: json['ownerName'] as String?,
    botName: json['botName'] as String?,
  );

  final String id;
  final String label;
  final ImChannelState state;
  final String? detail;
  final String? ownerId;
  final String? ownerName;
  final String? botName;

  /// 通道已配置（不等于事件消费在线）
  bool get configured => state != ImChannelState.unconfigured;
  bool get online => state == ImChannelState.online;
}

class ImBinding {
  const ImBinding({
    required this.channel,
    required this.chatId,
    required this.conversationId,
    required this.boundAt,
    required this.title,
    required this.missing,
  });

  factory ImBinding.fromJson(Map<String, dynamic> json) => ImBinding(
    channel: json['channel'] as String,
    chatId: json['chatId'] as String,
    conversationId: json['conversationId'] as String,
    boundAt: json['boundAt'] as String,
    title: json['title'] as String? ?? '',
    missing: json['missing'] as bool? ?? false,
  );

  final String channel;
  final String chatId;
  final String conversationId;
  final String boundAt;
  final String title;
  final bool missing;
}

/// 配对码：六位数字，一小时有效，一次性
class ImPairTicket {
  const ImPairTicket({required this.code, required this.expiresAt});

  factory ImPairTicket.fromJson(Map<String, dynamic> json) =>
      ImPairTicket(code: json['code'] as String, expiresAt: (json['expiresAt'] as num).toInt());

  final String code;
  final int expiresAt;
}

class ImRegisterBegin {
  const ImRegisterBegin({required this.verificationUrl, required this.expiresAt, required this.intervalSec});

  factory ImRegisterBegin.fromJson(Map<String, dynamic> json) => ImRegisterBegin(
    verificationUrl: json['verificationUrl'] as String,
    expiresAt: (json['expiresAt'] as num).toInt(),
    intervalSec: (json['intervalSec'] as num).toInt(),
  );

  final String verificationUrl;
  final int expiresAt;
  final int intervalSec;
}

enum ImRegisterStatus { pending, completed, expired, denied, error, unknown }

ImRegisterStatus imRegisterStatusOf(String? raw) => switch (raw) {
  'pending' => ImRegisterStatus.pending,
  'completed' => ImRegisterStatus.completed,
  'expired' => ImRegisterStatus.expired,
  'denied' => ImRegisterStatus.denied,
  'error' => ImRegisterStatus.error,
  _ => ImRegisterStatus.unknown,
};

class ImRegisterOutcome {
  const ImRegisterOutcome({
    required this.status,
    this.intervalSec,
    this.message,
    this.appId,
    this.botName,
    this.ownerName,
    this.tenantName,
  });

  factory ImRegisterOutcome.fromJson(Map<String, dynamic> json) => ImRegisterOutcome(
    status: imRegisterStatusOf(json['status'] as String?),
    intervalSec: (json['intervalSec'] as num?)?.toInt(),
    message: json['message'] as String?,
    appId: json['appId'] as String?,
    botName: json['botName'] as String?,
    ownerName: json['ownerName'] as String?,
    tenantName: json['tenantName'] as String?,
  );

  final ImRegisterStatus status;
  final int? intervalSec;
  final String? message;
  final String? appId;
  final String? botName;
  final String? ownerName;
  final String? tenantName;
}
