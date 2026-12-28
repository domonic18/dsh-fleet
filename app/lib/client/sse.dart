// 按平台选实现：Web 走 fetch 流，VM（flutter test）只有抛错桩；共用类型与解码器留在这里
export 'sse_decoder.dart';
export 'sse_vm.dart' if (dart.library.js_interop) 'sse_web.dart';

enum SseStatus { connecting, online, offline }

typedef SseFrameHandler = void Function(Map<String, dynamic> frame);
