import 'dart:async';
import 'dart:js_interop';

import 'package:web/web.dart' as web;

import 'file_picker.dart';

// 隐式 <input type=file multiple>：读完即移除节点；取消选择时浏览器发 cancel 事件，回空表避免 UI 卡在等待
Future<List<PickedFile>> pickFiles() {
  final input = web.HTMLInputElement()
    ..type = 'file'
    ..multiple = true;
  final completer = Completer<List<PickedFile>>();
  web.document.body?.append(input);
  input.addEventListener(
    'change',
    (web.Event _) {
      final files = input.files;
      if (files == null) return;
      Future.wait([for (var index = 0; index < files.length; index += 1) readPickedFile(files.item(index))])
          .then(completer.complete, onError: completer.completeError);
    }.toJS,
  );
  input.addEventListener(
    'cancel',
    (web.Event _) {
      completer.complete(const []);
    }.toJS,
  );
  input.click();
  return completer.future.whenComplete(() {
    input.remove();
  });
}

Future<PickedFile> readPickedFile(web.File? file) async {
  if (file == null) throw const FormatException('文件不可读');
  final bytes = (await file.arrayBuffer().toDart).toDart.asUint8List();
  return PickedFile(name: file.name, mimeType: file.type, size: file.size, bytes: bytes);
}
