// 按平台选实现：Web 走 fetch 流，VM（flutter test）只有抛错桩；共用类型与解码器留在这里
export 'sse_decoder.dart';
export 'sse_vm.dart' if (dart.library.js_interop) 'sse_web.dart';

import 'api.dart';

enum SseStatus { connecting, online, offline }

typedef SseFrameHandler = void Function(Map<String, dynamic> frame);

/// 建出来的流连接：状态层只需要 start / stop
abstract interface class SseConnection {
  void start();
  void stop();
}

/// 建流的工厂：状态层经 provider 注入，测试换成假客户端喂帧
typedef SseClientFactory =
    SseConnection Function({
      required String path,
      required SseFrameHandler onFrame,
      void Function(SseStatus status)? onStatus,
      void Function(ApiException error)? onError,
    });

/// 把一帧交给处理器。处理器抛错是程序问题（帧形状不符），不是传输异常：
/// 返回错误交由调用方停流上报，重连只会重放同一帧
ApiException? deliverFrame(SseFrameHandler onFrame, Map<String, dynamic> frame) {
  try {
    onFrame(frame);
    return null;
  } catch (error) {
    return ApiException(0, '事件帧处理失败：$error');
  }
}
