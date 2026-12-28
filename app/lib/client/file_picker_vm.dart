import 'file_picker.dart';

Never _unsupported() => throw UnsupportedError('文件选择仅 Web 平台可用');

Future<List<PickedFile>> pickFiles() => _unsupported();
