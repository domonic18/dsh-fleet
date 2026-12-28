// 按平台选实现：Web 走 Blob，VM（flutter test）只有抛错桩
export 'download_vm.dart' if (dart.library.js_interop) 'download_web.dart';
