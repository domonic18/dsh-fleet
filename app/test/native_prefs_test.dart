import 'dart:convert';
import 'dart:io';

import 'package:fleet/client/prefs_vm.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  late Directory dir;
  late String prefsPath;

  setUp(() async {
    resetNativePrefsForTest();
    dir = await Directory.systemTemp.createTemp('fleet-prefs-test-');
    prefsPath = '${dir.path}/prefs/desktop-prefs.json';
  });

  tearDown(() async {
    resetNativePrefsForTest();
    if (await dir.exists()) await dir.delete(recursive: true);
  });

  test('未 initNativePrefs 前只写内存不落盘，初始化后 writePref 原子持久化并可读回', () async {
    writePref('theme', 'dark');
    expect(readPref('theme'), 'dark');
    expect(await File(prefsPath).exists(), isFalse);

    await initNativePrefs(prefsPath);
    writePref('sidebar', 'collapsed');
    writePref('theme', 'light');

    final file = File(prefsPath);
    final deadline = DateTime.now().add(const Duration(seconds: 5));
    var persisted = false;
    while (DateTime.now().isBefore(deadline) && !persisted) {
      if (await file.exists()) {
        final content = await file.readAsString();
        final map = jsonDecode(content) as Map<String, dynamic>;
        if (map['theme'] == 'light' && map['sidebar'] == 'collapsed') persisted = true;
      }
      if (!persisted) await Future<void>.delayed(const Duration(milliseconds: 20));
    }
    expect(persisted, isTrue, reason: 'writePref 应在后台把最新快照落盘');

    resetNativePrefsForTest();
    expect(readPref('theme'), isNull);
    await initNativePrefs(prefsPath);
    expect(readPref('theme'), 'light');
    expect(readPref('sidebar'), 'collapsed');
  });

  test('initNativePrefs 容忍缺失文件与损坏 JSON', () async {
    await initNativePrefs('$prefsPath-missing');
    expect(readPref('theme'), isNull);

    await File(prefsPath).parent.create(recursive: true);
    await File(prefsPath).writeAsString('{broken');
    await initNativePrefs(prefsPath);
    expect(readPref('theme'), isNull);
  });
}
