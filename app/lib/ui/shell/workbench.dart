import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../state/shell_nav.dart';
import '../agents/agents_page.dart';
import '../settings/agent_config_page.dart';
import '../settings/model_config_page.dart';
import '../settings/settings_page.dart';

class WorkbenchShell extends ConsumerWidget {
  const WorkbenchShell({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final page = ref.watch(shellPageProvider);
    return Scaffold(
      // IndexedStack 保住各页的选中态与滚动位置
      body: IndexedStack(
        index: page,
        children: const [AgentsPage(), AgentConfigPage(), ModelConfigPage(), SettingsPage()],
      ),
    );
  }
}
