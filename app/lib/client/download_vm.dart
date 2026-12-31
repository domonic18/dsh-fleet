import 'dart:async';

import 'native_platform_bridge.dart';

// 桌面导出经 macOS NSSavePanel 让用户选位置保存
void downloadText(String name, String text, {String mime = 'text/plain;charset=utf-8'}) {
  unawaited(NativePlatformBridge.instance.saveTextFile(name: name, text: text));
}
