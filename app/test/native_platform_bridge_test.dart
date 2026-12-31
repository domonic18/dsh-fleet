import 'dart:convert';
import 'dart:io';

import 'package:fleet/client/download_vm.dart' as dl;
import 'package:fleet/client/file_picker.dart';
import 'package:fleet/client/file_picker_vm.dart' as fp;
import 'package:fleet/client/native_platform_bridge.dart';
import 'package:fleet/client/notifications_vm.dart' as notif;
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('fleet.desktop/native');
  final calls = <MethodCall>[];
  late Directory dir;
  late File sample;

  setUp(() async {
    calls.clear();
    dir = await Directory.systemTemp.createTemp('fleet-bridge-test-');
    sample = File('${dir.path}/note.md');
    await sample.writeAsString('你好桌面');
    var permission = 'default';
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(channel, (call) async {
      calls.add(call);
      switch (call.method) {
        case 'pickFiles':
          return [sample.path, 42];
        case 'saveFile':
          return '/tmp/saved.md';
        case 'notificationPermission':
        case 'requestNotificationPermission':
          permission = 'granted';
          return permission;
        case 'showNotification':
          return null;
      }
      return null;
    });
    NativePlatformBridge.instance = NativePlatformBridge();
  });

  tearDown(() async {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(channel, null);
    if (await dir.exists()) await dir.delete(recursive: true);
  });

  test('pickFiles 读取本地文件字节并按扩展名推断 MIME', () async {
    final files = await fp.pickFiles();
    expect(files, hasLength(1));
    expect(files.single.name, 'note.md');
    expect(files.single.mimeType, 'text/markdown');
    expect(files.single.size, (await sample.readAsBytes()).length);
    expect(utf8.decode(files.single.bytes), '你好桌面');
    expect(guessMimeType('a.PNG'), 'image/png');
    expect(guessMimeType('noext'), 'application/octet-stream');
  });

  test('downloadText 通过原生 saveFile 保存', () async {
    dl.downloadText('out.md', 'content');
    await Future<void>.delayed(const Duration(milliseconds: 50));
    final saved = calls.where((c) => c.method == 'saveFile').toList();
    expect(saved, hasLength(1));
    expect((saved.single.arguments as Map)['name'], 'out.md');
    expect((saved.single.arguments as Map)['text'], 'content');
  });

  test('通知只在 granted 时发送，权限查询失败降级 unsupported', () async {
    await notif.refreshNotificationPermission();
    notif.showNotification('标题', '正文');
    expect(calls.where((c) => c.method == 'showNotification'), hasLength(1));

    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(channel, (call) async {
      throw PlatformException(code: 'ERR');
    });
    final fresh = NativePlatformBridge();
    expect(await fresh.notificationPermission(), 'unsupported');
  });
}
