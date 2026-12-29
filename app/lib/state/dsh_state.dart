import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../client/api.dart';
import '../client/dto.dart';
import '../client/sse.dart';

// request/header 等事件体可达数十 KB，事件列表只留最近的，防长会话撑爆前端内存
const _maxEvents = 30;

class DshSessionState {
  DshSessionState({
    this.text = '',
    this.events = const [],
    this.sseStatus = SseStatus.connecting,
    this.running = false,
    this.notice,
    this.turnError,
  }) : fatal = null;

  DshSessionState.unavailable(String this.fatal)
    : text = '',
      events = const [],
      sseStatus = SseStatus.offline,
      running = false,
      notice = null,
      turnError = null;

  final String text;
  final List<Map<String, dynamic>> events;
  final SseStatus sseStatus;
  final bool running;
  final String? notice;
  final String? turnError;
  final String? fatal;

  DshSessionState copyWith({
    String? text,
    List<Map<String, dynamic>>? events,
    SseStatus? sseStatus,
    bool? running,
    String? notice,
    String? turnError,
    bool clearTurnError = false,
  }) => DshSessionState(
    text: text ?? this.text,
    events: events ?? this.events,
    sseStatus: sseStatus ?? this.sseStatus,
    running: running ?? this.running,
    notice: notice ?? this.notice,
    turnError: clearTurnError ? null : (turnError ?? this.turnError),
  );
}

class DshSessionController extends Notifier<DshSessionState?> {
  DshSessionController(this.sessionId);

  final String sessionId;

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
        // 首帧前 state 为 null，_mutate 会跳过，快照必须整体赋值重建
        _applySnapshot(frame['snapshot']);
      case 'assistant-stream':
        _onStreamFrame(frame['frame']);
      case 'event':
        _onEvent(frame['event']);
      case 'notice':
        _mutate((current) => current.copyWith(notice: frame['text'] as String?));
    }
  }

  // records 重放全部历史事件：重建累积文本，并按最后的 turn 事件推断回合是否仍在进行
  void _applySnapshot(dynamic snapshot) {
    final buffer = StringBuffer();
    var running = false;
    if (snapshot is Map<String, dynamic> && snapshot['records'] is List) {
      for (final record in snapshot['records'] as List) {
        if (record is! Map<String, dynamic>) continue;
        final event = record['event'];
        if (event is! Map<String, dynamic>) continue;
        switch (event['type']) {
          case 'assistant/message':
            buffer.write(_messageText(event));
            buffer.write('\n\n');
          case 'turn/start':
            running = true;
          case 'turn/end':
            running = false;
        }
      }
    }
    state = DshSessionState(text: buffer.toString(), sseStatus: SseStatus.online, running: running);
  }

  String _messageText(Map<String, dynamic> event) {
    final data = event['data'];
    final content = data is Map<String, dynamic> && data['message'] is Map<String, dynamic>
        ? (data['message'] as Map<String, dynamic>)['content']
        : null;
    if (content is! List) return '';
    final buffer = StringBuffer();
    for (final part in content) {
      final text = part is Map<String, dynamic> ? part['text'] : null;
      if (text is String) buffer.write(text);
    }
    return buffer.toString();
  }

  void _onStreamFrame(dynamic raw) {
    if (raw is! Map<String, dynamic>) return;
    switch (raw['type']) {
      case 'start':
        _mutate((current) => current.copyWith(running: true, clearTurnError: true));
      case 'chunk':
        // 只累积 text-delta（chunk.text 为字符串）；block-start/usage/finish 等类型无 text
        final chunk = raw['chunk'];
        final text = chunk is Map<String, dynamic> && chunk['text'] is String ? chunk['text'] as String : null;
        if (text != null) _mutate((current) => current.copyWith(text: current.text + text));
    }
  }

  void _onEvent(dynamic raw) {
    if (raw is! Map<String, dynamic>) return;
    final type = raw['type'];
    if (type == 'turn/start') {
      _mutate((current) => current.copyWith(running: true, clearTurnError: true));
    } else if (type == 'turn/end') {
      final data = raw['data'];
      final reason = data is Map<String, dynamic> ? data['reason'] : null;
      final error = reason is Map<String, dynamic> && reason['kind'] == 'error' ? _describeError(reason) : null;
      _mutate(
        (current) =>
            current.copyWith(running: false, turnError: error, clearTurnError: error == null),
      );
    }
    _pushEvent(raw);
  }

  // 凭据缺失等错误：message 在 reason.error 下；形状异常时原样透出便于排查
  String _describeError(Map<String, dynamic> reason) {
    final error = reason['error'];
    if (error is Map<String, dynamic> && error['message'] is String) return error['message'] as String;
    final message = reason['message'];
    if (message is String && message.isNotEmpty) return message;
    return '回合异常结束：${jsonEncode(reason)}';
  }

  void _pushEvent(Map<String, dynamic> event) {
    _mutate((current) {
      final events = [...current.events, event];
      if (events.length > _maxEvents) events.removeRange(0, events.length - _maxEvents);
      return current.copyWith(events: events);
    });
  }

  void _mutate(DshSessionState Function(DshSessionState current) update) {
    final current = state;
    if (current == null || current.fatal != null) return;
    state = update(current);
  }

  Future<void> prompt(String text) => postJson('/api/dsh/prompt', {'sessionId': sessionId, 'text': text});

  Future<void> cancel() => postJson('/api/dsh/cancel', {'sessionId': sessionId});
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
    await postJson('/api/dsh/selectModel', {
      'sessionId': sessionId,
      'provider': selection.provider,
      'model': selection.model,
      if (selection.reasoningEffort != null && selection.reasoningEffort!.isNotEmpty) 'reasoningEffort': selection.reasoningEffort,
    });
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
