// VM 单测桩：权限恒为 unsupported（设置页开关据此刻降级提示），页面恒可见（不弹通知）
const notificationUnsupported = 'unsupported';

String notificationPermission() => notificationUnsupported;

Future<String> requestNotificationPermission() async => notificationUnsupported;

void showNotification(String title, String body) {}

bool pageHidden() => false;
