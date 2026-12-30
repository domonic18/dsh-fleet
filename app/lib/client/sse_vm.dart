import 'api.dart';
import 'sse.dart';

// VM 单测不建流：要喂帧的测试覆盖 sseClientFactoryProvider，走到这里说明测错了层
class SseClient implements SseConnection {
  SseClient({required this.path, required this.onFrame, this.onStatus, this.onError});

  final String path;
  final SseFrameHandler onFrame;
  final void Function(SseStatus status)? onStatus;
  final void Function(ApiException error)? onError;

  @override
  void start() => throw UnsupportedError('SSE 仅 Web 平台可用');

  @override
  void stop() {}
}
