import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../client/api.dart';
import '../client/dto.dart';
import '../client/sse.dart';
import 'dsh_timeline.dart';

Map<String, dynamic> _selectModelBody(String sessionId, DshModelRef selection) => {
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

class DshSessionController extends Notifier<DshSessionState?> {
  DshSessionController(this.sessionId);

  final String sessionId;
  DshTimeline? _timeline;

  @override
  DshSessionState? build() {
    final client = SseClient(
      path: '/api/dsh/events?sessionId=${Uri.encodeQueryComponent(sessionId)}',
      onFrame: _onFrame,
      onStatus: (status) => _mutate((current) => current.copyWith(sseStatus: status)),
      onError: (error) => state = DshSessionState.unavailable(error.message),
    );
    client.start();
    ref.onDispose(client.stop);
    return null;
  }

  void _onFrame(Map<String, dynamic> frame) {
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
      case 'notice':
        _mutate((current) => current.copyWith(notice: frame['text'] as String?));
    }
  }

  void _publish() {
    final timeline = _timeline;
    final current = state;
    if (timeline == null || current == null || current.fatal != null) return;
    state = current.copyWith(projection: timeline.projection, sseStatus: SseStatus.online);
  }

  void _mutate(DshSessionState Function(DshSessionState current) update) {
    final current = state;
    if (current == null || current.fatal != null) return;
    state = update(current);
  }

  Future<void> prompt(String text) => postJson('/api/dsh/prompt', {'sessionId': sessionId, 'text': text});

  Future<void> cancel() => postJson('/api/dsh/cancel', {'sessionId': sessionId});

  Future<void> selectModel(DshModelRef selection) => postJson('/api/dsh/selectModel', _selectModelBody(sessionId, selection));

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

class DshSessionsNotifier extends AsyncNotifier<DshState> {
  @override
  Future<DshState> build() async => DshState.fromJson(await getJson('/api/dsh/state'));

  Future<void> refresh() async {
    state = await AsyncValue.guard(() async => DshState.fromJson(await getJson('/api/dsh/state')));
  }

  Future<SessionSummary> createSession({String? cwd}) async {
    final body = <String, dynamic>{};
    if (cwd != null && cwd.isNotEmpty) body['cwd'] = cwd;
    final map = await postJson('/api/dsh/session/create', body);
    final session = SessionSummary.fromJson(map['session'] as Map<String, dynamic>);
    await refresh();
    return session;
  }

  Future<void> selectModel(String sessionId, DshModelRef selection) async {
    await postJson('/api/dsh/selectModel', _selectModelBody(sessionId, selection));
  }

  // 行内管理都走宿主 RPC（归档 = dsh-Go 的删除语义，可撤销）；成功后重拉列表拿标题/置顶/归档集合
  Future<void> renameSession(String sessionId, String title) async {
    await postJson('/api/dsh/session/rename', {'sessionId': sessionId, 'title': title});
    await refresh();
  }

  Future<void> pinSession(String sessionId, bool pinned) async {
    await postJson('/api/dsh/session/pin', {'sessionId': sessionId, 'pinned': pinned});
    await refresh();
  }

  Future<void> archiveSession(String sessionId) async {
    await postJson('/api/dsh/session/archive', {'sessionId': sessionId});
    await refresh();
  }

  Future<void> unarchiveSession(String sessionId) async {
    await postJson('/api/dsh/session/unarchive', {'sessionId': sessionId});
    await refresh();
  }
}

final dshSessionsProvider = AsyncNotifierProvider<DshSessionsNotifier, DshState>(DshSessionsNotifier.new);

// 模型目录与会话列表分开拉：目录失败只影响新建时的下拉，不阻塞页面
final dshModelsProvider = FutureProvider.autoDispose<ModelsCatalog>((ref) async {
  final map = await getJson('/api/dsh/models');
  return ModelsCatalog.fromJson(map['catalog'] as Map<String, dynamic>);
});

final dshPermissionsProvider = FutureProvider.autoDispose<DshPermissionCatalog>((ref) async {
  final map = await getJson('/api/dsh/permissions');
  return DshPermissionCatalog.fromJson(map['catalog'] as Map<String, dynamic>);
});
