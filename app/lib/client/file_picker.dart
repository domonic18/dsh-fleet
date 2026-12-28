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
