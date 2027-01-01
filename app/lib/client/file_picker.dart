import 'dart:typed_data';

// 按平台选实现：Web 弹隐式 <input type=file>，VM（flutter test）只有抛错桩
export 'file_picker_vm.dart' if (dart.library.js_interop) 'file_picker_web.dart';

class PickedFile {
  const PickedFile({required this.name, required this.mimeType, required this.size, required this.bytes});

  final String name;
  final String mimeType;
  final int size;
  final Uint8List bytes;
}

// 原生桌面选择本地文件后自行猜 MIME（Web 由浏览器 File.type 提供）
String guessMimeType(String name) {
  final dot = name.lastIndexOf('.');
  final ext = dot >= 0 ? name.substring(dot + 1).toLowerCase() : '';
  return switch (ext) {
    'png' => 'image/png',
    'jpg' || 'jpeg' => 'image/jpeg',
    'gif' => 'image/gif',
    'webp' => 'image/webp',
    'svg' => 'image/svg+xml',
    'pdf' => 'application/pdf',
    'json' => 'application/json',
    'md' || 'markdown' => 'text/markdown',
    'txt' => 'text/plain',
    'csv' => 'text/csv',
    'zip' => 'application/zip',
    _ => 'application/octet-stream',
  };
}
