import 'package:flutter/services.dart';

// 桌面原生 Runner 通道（macOS Runner 的 AppDelegate 实现；参数与返回键名两边一致）
class NativePlatformBridge {
  NativePlatformBridge({MethodChannel? channel}) : _channel = channel ?? const MethodChannel('fleet.desktop/native');

  static NativePlatformBridge instance = NativePlatformBridge();

  final MethodChannel _channel;

  Future<List<String>> pickFilePaths() async {
    final list = await _channel.invokeMethod<List<dynamic>>('pickFiles');
    return [
      for (final item in list ?? const [])
        if (item is String) item,
    ];
  }

  Future<String?> saveTextFile({required String name, required String text}) =>
      _channel.invokeMethod<String>('saveFile', <String, dynamic>{'name': name, 'text': text});

  Future<String> notificationPermission() async {
    try {
      return await _channel.invokeMethod<String>('notificationPermission') ?? 'unsupported';
    } on PlatformException {
      return 'unsupported';
    } on MissingPluginException {
      return 'unsupported';
    }
  }

  Future<String> requestNotificationPermission() async {
    try {
      return await _channel.invokeMethod<String>('requestNotificationPermission') ?? 'unsupported';
    } on PlatformException {
      return 'unsupported';
    } on MissingPluginException {
      return 'unsupported';
    }
  }

  Future<void> showNotification(String title, String body) async {
    try {
      await _channel.invokeMethod<void>('showNotification', <String, dynamic>{'title': title, 'body': body});
    } on PlatformException {
      // 通知失败不影响会话主流程
    } on MissingPluginException {
      // 无原生通道（如 VM 测试）静默忽略
    }
  }
}
