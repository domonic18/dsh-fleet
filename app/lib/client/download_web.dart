import 'dart:js_interop';

import 'package:web/web.dart' as web;

// Blob + 隐式 <a download> 触发浏览器保存；同步 revoke 在部分浏览器会让下载丢链接，延后一拍
void downloadText(String name, String text, {String mime = 'text/plain;charset=utf-8'}) {
  final blob = web.Blob([text.toJS].toJS, web.BlobPropertyBag(type: mime));
  final url = web.URL.createObjectURL(blob);
  final anchor = web.HTMLAnchorElement()
    ..href = url
    ..download = name;
  web.document.body?.append(anchor);
  anchor.click();
  anchor.remove();
  Future<void>.delayed(const Duration(seconds: 1), () => web.URL.revokeObjectURL(url));
}
