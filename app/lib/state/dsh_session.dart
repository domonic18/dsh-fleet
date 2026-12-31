import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../client/api.dart';
import '../client/dsh_api.dart' as dsh_api;
import '../client/dto.dart';
import '../client/sse.dart';
import 'app_notifications.dart';
import 'dsh_timeline.dart';
import 'list_rules.dart';
import 'session_stream.dart';
import 'timeline.dart';
import 'turn_groups.dart';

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
  String get streamPath => dsh_api.dshStreamPath(sessionId);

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
    final projection = timeline.projection;
    final wasRunning = state?.projection?.running ?? false;
    updateIfLive((current) => current.copyWith(projection: projection, sseStatus: SseStatus.online));
    if (wasRunning && !projection.running) _notifyTurnEnd(projection);
  }

  // 回合收尾的系统通知与外部对话同一套；没打开的 DSH 会话宿主不给运行态，通知不了
  void _notifyTurnEnd(DshProjection projection) {
    final title = projection.title;
    final lastTurn = groupTurns(projection.entries, conversationRunning: false).lastOrNull;
    ref.read(appNotificationsProvider).deliver(
      TransitionNotice(
        title: title == null || title.isEmpty ? shortSessionId(sessionId) : title,
        body: lastTurn?.status == TurnStatus.error ? '回合出错' : '回合完成',
      ),
    );
  }

  Future<void> prompt(String text) => dsh_api.promptDshSession(sessionId, text);

  Future<void> cancel() => dsh_api.cancelDshSession(sessionId);

  Future<void> selectModel(DshModelRef selection) => dsh_api.selectDshModel(sessionId, selection);

  Future<void> setPermission(String preset) => dsh_api.setDshPermission(sessionId, preset);

  // 宿主按 itemId 逐条 splice；并发消费掉的消息会 404，忽略后继续清剩余
  Future<void> clearQueue() async {
    final queue = state?.projection?.queue ?? const <DshQueuedItem>[];
    for (final item in queue) {
      try {
        await dsh_api.removeDshQueuedItem(sessionId, item.id);
      } on ApiException {
        continue;
      }
    }
  }
}

// autoDispose：只保持当前打开会话的 SSE，切走即断，切回由 snapshot 重建
final dshSessionProvider = NotifierProvider.autoDispose
    .family<DshSessionController, DshSessionState?, String>(DshSessionController.new);
