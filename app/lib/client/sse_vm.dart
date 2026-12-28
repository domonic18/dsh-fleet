import 'api.dart';
import 'sse.dart';

// VM 单测不建流：Notifier 测试一律用子类覆盖 build()，走到这里说明测错了层
class SseClient {
  SseClient({required this.path, required this.onFrame, this.onStatus, this.onError});

  final String path;
  final SseFrameHandler onFrame;
  final void Function(SseStatus status)? onStatus;
  final void Function(ApiException error)? onError;

  void start() => throw UnsupportedError('SSE 仅 Web 平台可用');

  void stop() {}
}
