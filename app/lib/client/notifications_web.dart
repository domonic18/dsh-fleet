import 'dart:js_interop';

import 'package:web/web.dart' as web;

// 与 VM 桩同名的降级哨兵：极老浏览器没有 Notification 构造器时按不支持处理
const notificationUnsupported = 'unsupported';

String notificationPermission() {
  try {
    return web.Notification.permission;
  } catch (_) {
    return notificationUnsupported;
  }
}

Future<String> requestNotificationPermission() async {
  try {
    return (await web.Notification.requestPermission().toDart).toDart;
  } catch (_) {
    return notificationUnsupported;
  }
}

// 同 tag 覆盖旧通知：连续多次回合完成只留最新一条，不刷屏
void showNotification(String title, String body) {
  web.Notification(title, web.NotificationOptions(body: body, tag: 'dsh-fleet-turn'));
}

bool pageHidden() => web.document.hidden;
