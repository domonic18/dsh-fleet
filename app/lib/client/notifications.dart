// 桌面通知与页面可见性：Web 走 Notification API + document.hidden，VM（flutter test）不可用
export 'notifications_vm.dart' if (dart.library.js_interop) 'notifications_web.dart';
