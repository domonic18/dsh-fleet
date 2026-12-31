import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../client/sse.dart';

// 建流经 provider 注入：测试换成假客户端喂帧，生产一律真 SSE
final sseClientFactoryProvider = Provider<SseClientFactory>((ref) => SseClient.new);

/// 会话流状态的公共壳：连接状态、提示与致命错误；子类各带一份会话数据（对话记录 + 时间线 / DSH 投影）
abstract class SessionStreamState<S extends SessionStreamState<S>> {
  const SessionStreamState({required this.sseStatus, this.notice}) : fatal = null;

  const SessionStreamState.unavailable(String this.fatal) : sseStatus = SseStatus.offline, notice = null;

  final SseStatus sseStatus;
  final String? notice;
  final String? fatal;

  bool get isUnavailable => fatal != null;

  /// 只换壳上的字段，会话数据原样带回
  S withStream({SseStatus? sseStatus, String? notice});
}

/// 会话事件流控制器的共用外壳：按路径建流、维护连接状态与致命错误、销毁即停流；
/// 帧的含义（快照、事件、流式片段）由子类解释
abstract class SseSessionController<S extends SessionStreamState<S>> extends Notifier<S?> {
  String get streamPath;
  S unavailable(String message);
  void interpret(Map<String, dynamic> frame);

  SseConnection? _client;

  @override
  S? build() {
    final client = ref.read(sseClientFactoryProvider)(
      path: streamPath,
      onFrame: _handleFrame,
      onStatus: (status) => updateIfLive((current) => current.withStream(sseStatus: status)),
      onError: (error) => state = unavailable(error.message),
    );
    _client = client;
    client.start();
    ref.onDispose(client.stop);
    return null;
  }

  // 快照到来前（state 为 null）或已致命后到达的更新一律忽略
  void updateIfLive(S Function(S current) update) {
    final current = state;
    if (current == null || current.isUnavailable) return;
    state = update(current);
  }

  void _handleFrame(Map<String, dynamic> frame) {
    // 致命错误是终态：握手失败后流已停，迟到的帧不再改变状态
    final current = state;
    if (current != null && current.isUnavailable) return;
    if (frame['kind'] != 'notice') {
      interpret(frame);
      return;
    }
    // 对话已被删除：再连只会握手 404，停流等界面切走。按 code 判定，文案只给人看
    if (frame['code'] == 'deleted') _client?.stop();
    updateIfLive((current) => current.withStream(notice: frame['text'] as String?));
  }
}
