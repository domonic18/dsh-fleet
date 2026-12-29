import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../client/api.dart';
import '../client/dto.dart';
import '../client/sse.dart';
import 'app_state.dart';
import 'timeline.dart';

class ConversationState {
  ConversationState({
    required this.conversation,
    required this.timeline,
    this.sseStatus = SseStatus.connecting,
    this.notice,
  }) : fatal = null;

  ConversationState.unavailable(String this.fatal)
    : conversation = null,
      timeline = null,
      sseStatus = SseStatus.offline,
      notice = null;

  final ConversationRecord? conversation;
  final Timeline? timeline;
  final SseStatus sseStatus;
  final String? notice;
  final String? fatal;

  ConversationState copyWith({ConversationRecord? conversation, SseStatus? sseStatus, String? notice}) {
    return ConversationState(
      conversation: conversation ?? this.conversation,
      timeline: timeline,
      sseStatus: sseStatus ?? this.sseStatus,
      notice: notice ?? this.notice,
    );
  }
}

class ConversationController extends Notifier<ConversationState?> {
  ConversationController(this.conversationId);

  final String conversationId;
  SseClient? _sse;

  @override
  ConversationState? build() {
    final client = SseClient(
      path: '/api/agents/events?conversationId=${Uri.encodeQueryComponent(conversationId)}',
      onFrame: _onFrame,
      onStatus: _onStatus,
      onError: (error) => state = ConversationState.unavailable(error.message),
    );
    _sse = client;
    client.start();
    ref.onDispose(client.stop);
    return null;
  }

  void _onStatus(SseStatus status) {
    _mutate((current) => current.copyWith(sseStatus: status));
  }

  void _onFrame(Map<String, dynamic> frame) {
    switch (frame['kind']) {
      case 'snapshot':
        // 快照事件重放 + finalize 与 server 投影同语义；运行徽标由 UI 按 conversation.status 修正
        final conversation = ConversationRecord.fromJson(frame['conversation'] as Map<String, dynamic>);
        final timeline = replayEvents(
          (frame['events'] as List).map((record) => (record as Map<String, dynamic>)['event']),
          turnLive: conversation.status == 'running',
        );
        state = ConversationState(conversation: conversation, timeline: timeline, sseStatus: SseStatus.online);
        _markSeen(conversation);
      case 'status':
        final next = ConversationRecord.fromJson(frame['conversation'] as Map<String, dynamic>);
        // 状态翻转时同步目录快照：切走对话后列表行仍按快照判断运行中
        if (next.status != state?.conversation?.status) unawaited(ref.read(appStateProvider.notifier).sync());
        _markSeen(next);
        _mutate((current) => current.copyWith(conversation: next));
      case 'event':
        _mutate((current) {
          current.timeline?.apply(frame['event']);
          return current.copyWith();
        });
      case 'delta':
        _mutate((current) {
          current.timeline?.apply({
            'type': 'item-delta',
            'itemId': frame['itemId'],
            'field': frame['field'],
            'delta': frame['delta'],
          });
          return current.copyWith();
        });
      case 'notice':
        final text = frame['text'] as String? ?? '';
        _mutate((current) => current.copyWith(notice: text));
        if (text == '对话已删除') _sse?.stop();
    }
  }

  // 打开着的对话即视为已读：回合收尾（非 running）且确实落后时才打标记，避免每个 status 帧都发一次请求
  void _markSeen(ConversationRecord record) {
    if (!record.unread) return;
    unawaited(ref.read(appStateProvider.notifier).markSeen(record.id));
  }

  void _mutate(ConversationState Function(ConversationState current) update) {
    final current = state;
    if (current == null || current.fatal != null) return;
    state = update(current);
  }

  Future<void> prompt(String text, {List<String> attachmentIds = const []}) => postJson('/api/agents/conversation/prompt', {
    'conversationId': conversationId,
    'text': text,
    if (attachmentIds.isNotEmpty) 'attachmentIds': attachmentIds,
  });

  Future<void> respond(String requestId, Map<String, dynamic> decision) => postJson(
    '/api/agents/conversation/respond',
    {'conversationId': conversationId, 'requestId': requestId, 'decision': decision},
  );

  Future<void> cancel() => postJson('/api/agents/conversation/cancel', {'conversationId': conversationId});

  Future<void> clearQueue() => postJson('/api/agents/conversation/clearQueue', {'conversationId': conversationId});
}

// autoDispose：只保持当前打开对话的 SSE，切走即断，切回快照重建
final conversationProvider = NotifierProvider.autoDispose
    .family<ConversationController, ConversationState?, String>(ConversationController.new);
