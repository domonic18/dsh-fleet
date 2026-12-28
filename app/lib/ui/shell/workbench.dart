import 'package:material_ui/material_ui.dart';

import '../agents/agents_page.dart';
import '../dsh/dsh_page.dart';
import '../settings/settings_page.dart';

class WorkbenchShell extends StatefulWidget {
  const WorkbenchShell({super.key});

  @override
  State<WorkbenchShell> createState() => _WorkbenchShellState();
}

class _WorkbenchShellState extends State<WorkbenchShell> {
  int _index = 0;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Scaffold(
      body: Row(
        children: [
          NavigationRail(
            selectedIndex: _index,
            onDestinationSelected: (index) => setState(() => _index = index),
            leading: Padding(
              padding: const EdgeInsets.only(top: 14, bottom: 8),
              child: Container(
                width: 36,
                height: 36,
                decoration: BoxDecoration(color: scheme.primaryContainer, borderRadius: BorderRadius.circular(10)),
                child: Icon(Icons.grid_view_rounded, size: 20, color: scheme.primary),
              ),
            ),
            labelType: NavigationRailLabelType.all,
            destinations: const [
              NavigationRailDestination(
                icon: Icon(Icons.smart_toy_outlined),
                selectedIcon: Icon(Icons.smart_toy),
                label: Text('外部 Agent'),
              ),
              NavigationRailDestination(
                icon: Icon(Icons.psychology_outlined),
                selectedIcon: Icon(Icons.psychology),
                label: Text('原生会话'),
              ),
              NavigationRailDestination(
                icon: Icon(Icons.settings_outlined),
                selectedIcon: Icon(Icons.settings),
                label: Text('设置'),
              ),
            ],
          ),
          const VerticalDivider(width: 1),
          // IndexedStack 保住各页的选中态与滚动位置
          Expanded(
            child: IndexedStack(
              index: _index,
              children: const [AgentsPage(), DshPage(), SettingsPage()],
            ),
          ),
        ],
      ),
    );
  }
}
