// 语义树开着时输入框的编辑态靠 DOM 焦点同步：Web 上记下鼠标按下带来的输入框焦点变化，VM（flutter test）没有 DOM 焦点
export 'browser_text_focus_vm.dart' if (dart.library.js_interop) 'browser_text_focus_web.dart';
