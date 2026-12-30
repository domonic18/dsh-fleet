import 'package:fleet/client/api.dart';
import 'package:fleet/client/sse.dart';
import 'package:fleet/state/session_stream.dart';
import 'package:flutter_riverpod/misc.dart' show Override;

/// 假流连接：不建流，测试直接喂帧、改连接状态、报致命错误
class FakeSseConnection implements SseConnection {
  FakeSseConnection({required this.path, required this.onFrame, this.onStatus, this.onError});

  final String path;
  final SseFrameHandler onFrame;
  final void Function(SseStatus status)? onStatus;
  final void Function(ApiException error)? onError;

  int starts = 0;
  int stops = 0;

  @override
  void start() => starts++;

  @override
  void stop() => stops++;

  void emit(Map<String, dynamic> frame) => onFrame(frame);

  void setStatus(SseStatus status) => onStatus?.call(status);

  void fail(String message) => onError?.call(ApiException(0, message));
}

/// 记录每次建出的连接：覆写 sseClientFactoryProvider 后按创建顺序取用
class FakeSseFactory {
  final connections = <FakeSseConnection>[];

  Override get override => sseClientFactoryProvider.overrideWith((ref) => create);

  FakeSseConnection create({
    required String path,
    required SseFrameHandler onFrame,
    void Function(SseStatus status)? onStatus,
    void Function(ApiException error)? onError,
  }) {
    final connection = FakeSseConnection(path: path, onFrame: onFrame, onStatus: onStatus, onError: onError);
    connections.add(connection);
    return connection;
  }
}
