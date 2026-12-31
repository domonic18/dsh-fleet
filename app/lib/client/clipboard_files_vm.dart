import 'clipboard_files.dart';

// VM 单测不接 DOM：页面测试直接给输入区喂 onPasteFiles 回调
void Function() onClipboardPaste({required bool Function() canHandle, required ClipboardFilesHandler onFiles}) => () {};
