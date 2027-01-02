import 'package:flutter/widgets.dart';

import 'native_platform_bridge.dart';

// 原生桌面通知：权限状态缓存为同步值供设置开关读取，桌面启动器先 await refreshNotificationPermission()
const notificationUnsupported = 'unsupported';

String _permission = notificationUnsupported;
bool _pageHidden = false;
bool _lifecycleBound = false;

String notificationPermission() => _permission;

Future<void> refreshNotificationPermission() async {
  _permission = await NativePlatformBridge.instance.notificationPermission();
}

Future<String> requestNotificationPermission() async {
  _permission = await NativePlatformBridge.instance.requestNotificationPermission();
  return _permission;
}

void showNotification(String title, String body) {
  if (_permission != 'granted') return;
  NativePlatformBridge.instance.showNotification(title, body);
}

bool pageHidden() => _pageHidden;

// 原生窗口切到后台/最小化时视为「页面不可见」，回合结束才弹桌面通知（与 Web document.hidden 语义对齐）
void initNativePageVisibility() {
  if (_lifecycleBound) return;
  _lifecycleBound = true;
  WidgetsBinding.instance.addObserver(_NativeLifecycleObserver());
}

class _NativeLifecycleObserver with WidgetsBindingObserver {
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _pageHidden = switch (state) {
      AppLifecycleState.resumed => false,
      AppLifecycleState.inactive ||
      AppLifecycleState.paused ||
      AppLifecycleState.hidden ||
      AppLifecycleState.detached => true,
    };
  }
}
