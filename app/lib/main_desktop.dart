import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import 'client/browser_text_focus.dart';
import 'client/notifications_vm.dart';
import 'desktop/desktop_app.dart';
import 'desktop/desktop_env.dart';
import 'ui/common/context_menu_region.dart';

// 桌面原生入口：与 Web 的 main.dart 分离，避免 dart:io 与 Process 进入 Web 编译产物
void main() {
  WidgetsFlutterBinding.ensureInitialized();
  installContextMenuSupport();
  installBrowserTextFocusGuard();
  initNativePageVisibility();
  refreshNotificationPermission();
  final paths = resolveDesktopPaths();
  runApp(
    ProviderScope(
      child: DesktopRoot(serverOptions: paths.serverOptions, prefsFilePath: paths.prefsFilePath),
    ),
  );
}
