import 'dart:js_interop';

import 'package:web/web.dart' as web;

import 'clipboard_files.dart';
import 'file_picker_web.dart' show readPickedFile;

// 全局 paste：剪贴板里有文件 / 图片（截图、复制的文件）且 canHandle() 时接管，preventDefault 必须同步调；
// 纯文本粘贴、接不了（没聚焦、当前会话不支持附件）都原样放行。返回退订函数
void Function() onClipboardPaste({required bool Function() canHandle, required ClipboardFilesHandler onFiles}) {
  final listener = ((web.Event raw) {
    final files = (raw as web.ClipboardEvent).clipboardData?.files;
    if (files == null || files.length == 0 || !canHandle()) return;
    raw.preventDefault();
    final picked = <web.File>[for (var index = 0; index < files.length; index += 1) ?files.item(index)];
    Future.wait(picked.map(readPickedFile)).then(onFiles, onError: (_) {});
  }).toJS;
  web.document.addEventListener('paste', listener);
  return () => web.document.removeEventListener('paste', listener);
}
