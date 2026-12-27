import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import 'ui/shell/workbench.dart';

void main() => runApp(const ProviderScope(child: FleetApp()));

class FleetApp extends StatelessWidget {
  const FleetApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'dsh-fleet',
      theme: ThemeData(colorSchemeSeed: Colors.indigo),
      home: const WorkbenchShell(),
    );
  }
}
