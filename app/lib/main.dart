import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import 'ui/shell/workbench.dart';
import 'ui/theme/fleet_theme.dart';

void main() => runApp(const ProviderScope(child: FleetApp()));

class FleetApp extends StatelessWidget {
  const FleetApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'dsh-fleet',
      theme: fleetTheme(),
      themeMode: ThemeMode.dark,
      home: const WorkbenchShell(),
    );
  }
}
