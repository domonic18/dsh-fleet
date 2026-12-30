import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../client/api.dart';
import '../client/dto.dart';
import '../client/sse.dart';
import 'dsh_timeline.dart';
import 'session_stream.dart';

Map<String, dynamic> dshSelectModelBody(String sessionId, DshModelRef selection) => {
  'sessionId': sessionId,
  'provider': selection.provider,
  'model': selection.model,
  if (selection.reasoningEffort != null && selection.reasoningEffort!.isNotEmpty) 'reasoningEffort': selection.reasoningEffort,
};

class DshSessionState {
  DshSessionState({required this.projection, this.sseStatus = SseStatus.connecting, this.notice}) : fatal = null;

  DshSessionState.unavailable(String this.fatal)
    : projection = null,
      sseStatus = SseStatus.offline,
      notice = null;

  final DshProjection? projection;
  final SseStatus sseStatus;
  final String? notice;
  final String? fatal;

  DshSessionState copyWith({DshProjection? projection, SseStatus? sseStatus, String? notice}) => DshSessionState(
    projection: projection ?? this.projection,
    sseStatus: sseStatus ?? this.sseStatus,
    notice: notice ?? this.notice,
  );
}

class DshSessionController extends SseSessionController<DshSessionState> {
  DshSessionController(this.sessionId);

  final String sessionId;
  DshTimeline? _timeline;

  @override
  String get streamPath => '/api/dsh/events?sessionId=${Uri.encodeQueryComponent(sessionId)}';

  @override
  DshSessionState unavailable(String message) => DshSessionState.unavailable(message);

  @override
  bool isUnavailable(DshSessionState state) => state.fatal != null;

  @override
  DshSessionState withStatus(DshSessionState current, SseStatus status) => current.copyWith(sseStatus: status);

  @override
  DshSessionState withNotice(DshSessionState current, String? text) => current.copyWith(notice: text);

  @override
  void interpret(Map<String, dynamic> frame) {
    switch (frame['kind']) {
      case 'snapshot':
        final snapshot = frame['snapshot'];
        if (snapshot is! Map) return;
        _timeline = DshTimeline.fromSnapshot(Map<String, dynamic>.from(snapshot));
        state = DshSessionState(projection: _timeline!.projection, sseStatus: SseStatus.online);
      case 'assistant-stream':
        final raw = frame['frame'];
        if (_timeline == null || raw is! Map) return;
        _timeline!.applyStreamFrame(raw);
        _publish();
      case 'event':
        final event = frame['event'];
        if (_timeline == null || event is! Map) return;
        _timeline!.applyEvent(event);
        _publish();
    }
  }

  void _publish() {
    final timeline = _timeline;
    if (timeline == null) return;
    updateIfLive((current) => current.copyWith(projection: timeline.projection, sseStatus: SseStatus.online));
  }

  Future<void> prompt(String text) => postJson('/api/dsh/prompt', {'sessionId': sessionId, 'text': text});

  Future<void> cancel() => postJson('/api/dsh/cancel', {'sessionId': sessionId});

  Future<void> selectModel(DshModelRef selection) => postJson('/api/dsh/selectModel', dshSelectModelBody(sessionId, selection));

  Future<void> setPermission(String preset) => postJson('/api/dsh/permission', {'sessionId': sessionId, 'preset': preset});

  // 宿主按 itemId 逐条 splice；并发消费掉的消息会 404，忽略后继续清剩余
  Future<void> clearQueue() async {
    final queue = state?.projection?.queue ?? const <DshQueuedItem>[];
    for (final item in queue) {
      try {
        await postJson('/api/dsh/queue/remove', {'sessionId': sessionId, 'itemId': item.id});
      } on ApiException {
        continue;
      }
    }
  }
}

// autoDispose：只保持当前打开会话的 SSE，切走即断，切回由 snapshot 重建
final dshSessionProvider = NotifierProvider.autoDispose
    .family<DshSessionController, DshSessionState?, String>(DshSessionController.new);
