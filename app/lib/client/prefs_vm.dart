import 'dart:convert';
import 'dart:io';

// 同步读写内存表（所有调用方都按同步 API 消费）；桌面壳在服务就绪后调 initNativePrefs(file) 载入磁盘文件，
// 此后每次 writePref 更新内存并按串行链异步落盘。默认 file 为 null（VM 单测纯内存，不写磁盘）。
final Map<String, String> _store = {};
String? _prefsFile;
Future<void> _writeChain = Future.value();

String? readPref(String key) => _store[key];

void writePref(String key, String value) {
  _store[key] = value;
  _schedulePersist();
}

Future<void> initNativePrefs(String filePath) async {
  _prefsFile = filePath;
  try {
    final file = File(filePath);
    if (!await file.exists()) return;
    final decoded = jsonDecode(await file.readAsString());
    if (decoded is Map<String, dynamic>) {
      for (final entry in decoded.entries) {
        if (entry.value is String) _store[entry.key] = entry.value as String;
      }
    }
  } on FormatException {
    // 损坏的偏好文件按默认值启动，不阻塞桌面启动
  } on FileSystemException {
    // 读不到文件同样用默认偏好
  }
}

void resetNativePrefsForTest() {
  _prefsFile = null;
  _store.clear();
}

void _schedulePersist() {
  final path = _prefsFile;
  if (path == null) return;
  final snapshot = jsonEncode(_store);
  _writeChain = _writeChain
      .then((_) async {
        final file = File(path);
        await file.parent.create(recursive: true);
        final tmp = File('$path.tmp');
        await tmp.writeAsString(snapshot, flush: true);
        await tmp.rename(path);
      })
      .catchError((Object _) {});
}
