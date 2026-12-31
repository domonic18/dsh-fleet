import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'api.dart';
import 'native_http_config.dart';
import 'sse.dart';

// 与 sse_web.dart 语义一致的原生流：重连退避 1→30s、snapshot 归零退避、409/5xx 退避重连、
// 其余 4xx 终态报错不重连、帧处理抛错停流不重连
class SseClient implements SseConnection {
  SseClient({required this.path, required this.onFrame, this.onStatus, this.onError});

  final String path;
  final SseFrameHandler onFrame;
  final void Function(SseStatus status)? onStatus;
  final void Function(ApiException error)? onError;

  static const _maxDelay = Duration(seconds: 30);

  int _attempts = 0;
  int _generation = 0;
  bool _stopped = true;
  Timer? _retry;
  HttpClient? _client;

  @override
  void start() {
    if (!_stopped) return;
    _stopped = false;
    Future.microtask(() => _connect(_generation));
  }

  @override
  void stop() {
    _stopped = true;
    _generation += 1;
    _retry?.cancel();
    _retry = null;
    _client?.close(force: true);
    _client = null;
  }

  void _setStatus(SseStatus status) => onStatus?.call(status);

  bool _stale(int gen) => _stopped || gen != _generation;

  Future<void> _connect(int gen) async {
    if (_stale(gen)) return;
    _setStatus(SseStatus.connecting);
    final client = nativeHttpConfig.newClient();
    _client = client;
    try {
      final uri = resolveNativeUri(path);
      final request = await client.getUrl(uri);
      request.headers.set(HttpHeaders.acceptHeader, 'text/event-stream');
      final token = nativeTokenHeaders();
      if (token != null) token.forEach(request.headers.set);
      final response = await request.close();
      if (_stale(gen)) return;
      if (response.statusCode != 200) {
        final text = await response.transform(utf8.decoder).join();
        if (_stale(gen)) return;
        if (response.statusCode == 409 || response.statusCode >= 500) {
          _client = null;
          client.close(force: true);
          _setStatus(SseStatus.offline);
          _scheduleReconnect();
          return;
        }
        _failHandshake(response.statusCode, text);
        client.close(force: true);
        return;
      }
      _setStatus(SseStatus.online);
      final decoder = SseDecoder();
      await for (final chunk in response) {
        if (_stale(gen)) break;
        final bytes = chunk is Uint8List ? chunk : Uint8List.fromList(chunk);
        for (final frame in decoder.push(bytes)) {
          if (frame['kind'] == 'snapshot') _attempts = 0;
          final failure = deliverFrame(onFrame, frame);
          if (failure != null) {
            _abortStream(failure, client);
            return;
          }
        }
      }
    } catch (_) {
      if (_stale(gen)) return;
    } finally {
      client.close(force: true);
      if (identical(_client, client)) _client = null;
    }
    if (_stale(gen)) return;
    _setStatus(SseStatus.offline);
    _scheduleReconnect();
  }

  void _abortStream(ApiException error, HttpClient client) {
    _stopped = true;
    _generation += 1;
    _retry?.cancel();
    _client = null;
    client.close(force: true);
    _setStatus(SseStatus.offline);
    onError?.call(error);
  }

  void _failHandshake(int status, String text) {
    _stopped = true;
    String message = 'SSE 握手失败（HTTP $status）';
    try {
      final map = jsonDecode(text) as Map<String, dynamic>;
      message = (map['error'] as String?) ?? message;
    } on FormatException {
      // 非 JSON 错误体用默认文案
    }
    _setStatus(SseStatus.offline);
    onError?.call(ApiException(status, message));
  }

  void _scheduleReconnect() {
    final shift = _attempts < 5 ? _attempts : 5;
    _attempts += 1;
    final delay = Duration(seconds: 1 << shift);
    _retry?.cancel();
    final gen = _generation;
    _retry = Timer(delay > _maxDelay ? _maxDelay : delay, () => _connect(gen));
  }
}
