import 'dart:io';

import 'file_picker.dart';
import 'native_platform_bridge.dart';

// 原生桌面经 macOS NSOpenPanel 选文件，Dart 侧读取字节交给既有附件上传链
Future<List<PickedFile>> pickFiles() async {
  final paths = await NativePlatformBridge.instance.pickFilePaths();
  final result = <PickedFile>[];
  for (final path in paths) {
    final file = File(path);
    final bytes = await file.readAsBytes();
    final name = path.split(Platform.pathSeparator).last;
    result.add(PickedFile(name: name, mimeType: guessMimeType(name), size: bytes.length, bytes: bytes));
  }
  return result;
}
