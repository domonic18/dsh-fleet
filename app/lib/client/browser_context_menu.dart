// 浏览器原生右键菜单：Web 默认不屏蔽（会吞掉右键的松开事件），VM（flutter test）没有原生菜单
export 'browser_context_menu_vm.dart' if (dart.library.js_interop) 'browser_context_menu_web.dart';
