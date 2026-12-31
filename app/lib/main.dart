import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import 'client/browser_text_focus.dart';
import 'state/prefs.dart';
import 'ui/common/context_menu_region.dart';
import 'ui/shell/workbench.dart';
import 'ui/theme/fleet_theme.dart';

void main() {
  installContextMenuSupport();
  installBrowserTextFocusGuard();
  runApp(const ProviderScope(child: FleetApp()));
}

class FleetApp extends ConsumerWidget {
  const FleetApp({this.home = const WorkbenchShell(), super.key});

  final Widget home;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final scale = ref.watch(prefsProvider.select((prefs) => prefs.fontSize.scale));
    return MaterialApp(
      title: 'dsh-fleet',
      theme: fleetTheme(),
      themeMode: ThemeMode.dark,
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context).copyWith(textScaler: TextScaler.linear(scale)),
        child: child ?? const SizedBox.shrink(),
      ),
      home: home,
    );
  }
}
