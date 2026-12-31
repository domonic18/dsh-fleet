import 'dart:async';
import 'dart:convert';
import 'dart:js_interop';

import 'package:web/web.dart' as web;

import 'api.dart';
import 'sse.dart';

class SseClient implements SseConnection {
  SseClient({required this.path, required this.onFrame, this.onStatus, this.onError});

  final String path;
  final SseFrameHandler onFrame;
  final void Function(SseStatus status)? onStatus;
  final void Function(ApiException error)? onError;

  static const _maxDelay = Duration(seconds: 30);

  int _attempts = 0;
  bool _stopped = true;
  Timer? _retry;
  web.AbortController? _abort;

  @override
  void start() {
    if (!_stopped) return;
    _stopped = false;
    // 延后到微任务：start 常在 Notifier.build 内调用，同步回调会在 state 初始化完成前读 state 而抛错
    Future.microtask(_connect);
  }

  @override
  void stop() {
    _stopped = true;
    _retry?.cancel();
    _abort?.abort();
    _abort = null;
  }

  void _setStatus(SseStatus status) => onStatus?.call(status);

  Future<void> _connect() async {
    if (_stopped) return;
    _setStatus(SseStatus.connecting);
    final abort = web.AbortController();
    _abort = abort;
    try {
      final response = await web.window.fetch(path.toJS, web.RequestInit(signal: abort.signal)).toDart;
      // stop() 与握手并发时 abort 可能晚于 fetch 完成，其后不得再回调（provider 可能已销毁）
      if (_stopped) return;
      if (response.status != 200) {
        final text = (await response.text().toDart).toDart;
        if (_stopped) return;
        // 409（设备暂时不在线）与 5xx（远端重连中 / 服务未就绪）是暂时态：退避重连；
        // 其余 4xx（对话不存在等）是终态，交给上层处理
        if (response.status == 409 || response.status >= 500) {
          _abort = null;
          _setStatus(SseStatus.offline);
          _scheduleReconnect();
          return;
        }
        await _failHandshake(response.status, text);
        return;
      }
      final body = response.body;
      if (body == null) {
        onError?.call(const ApiException(0, 'SSE 无响应体'));
        return;
      }
      final reader = body.getReader() as web.ReadableStreamDefaultReader;
      _setStatus(SseStatus.online);
      final decoder = SseDecoder();
      while (!_stopped) {
        final chunk = await reader.read().toDart;
        if (_stopped || chunk.done) break;
        for (final frame in decoder.push((chunk.value as JSUint8Array).toDart)) {
          // 重连后首帧即 snapshot，收到即归零退避
          if (frame['kind'] == 'snapshot') _attempts = 0;
          final failure = deliverFrame(onFrame, frame);
          if (failure != null) {
            _abortStream(failure);
            return;
          }
        }
      }
    } catch (error) {
      if (_stopped) return;
      // 流中断（服务端重启/连接被杀）走统一退避重连
    }
    _abort = null;
    if (_stopped) return;
    _setStatus(SseStatus.offline);
    _scheduleReconnect();
  }

  // 帧处理器抛错：重连只会重放同一帧，停流并上报
  void _abortStream(ApiException error) {
    _stopped = true;
    _abort?.abort();
    _abort = null;
    _setStatus(SseStatus.offline);
    onError?.call(error);
  }

  // 握手被 4xx/5xx 拒绝不重连：对话不存在等终态交给上层处理
  Future<void> _failHandshake(int status, String text) async {
    _abort = null;
    _stopped = true;
    String message = 'SSE 握手失败（HTTP $status）';
    try {
      final map = jsonDecode(text) as Map<String, dynamic>;
      message = (map['error'] as String?) ?? message;
    } on FormatException {
      // 非 JSON 错误体，用默认文案
    }
    _setStatus(SseStatus.offline);
    onError?.call(ApiException(status, message));
  }

  void _scheduleReconnect() {
    final shift = _attempts < 5 ? _attempts : 5;
    _attempts += 1;
    final delay = Duration(seconds: 1 << shift);
    _retry?.cancel();
    _retry = Timer(delay > _maxDelay ? _maxDelay : delay, _connect);
  }
}
