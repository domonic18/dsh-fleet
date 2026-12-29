// 本地偏好持久化：Web 走 localStorage，VM（flutter test）走内存表
export 'prefs_vm.dart' if (dart.library.js_interop) 'prefs_web.dart';
