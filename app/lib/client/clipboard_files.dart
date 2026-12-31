// 剪贴板粘贴文件：Web 监听 paste 事件，VM（flutter test）是空操作桩
import 'file_picker.dart';

export 'clipboard_files_vm.dart' if (dart.library.js_interop) 'clipboard_files_web.dart';

typedef ClipboardFilesHandler = void Function(List<PickedFile> files);
