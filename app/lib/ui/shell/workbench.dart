import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../state/shell_nav.dart';
import '../agents/agents_page.dart';
import '../devices/devices_page.dart';
import '../settings/settings_page.dart';
import 'app_rail.dart';
import 'sidebar_frame.dart' show shellDividerWidth;
import 'status_bar.dart';
import 'title_bar.dart';

/// 外壳（orca 式）：标题栏通栏，下接 图标栏 | 页面区，底部状态栏
class WorkbenchShell extends ConsumerWidget {
  const WorkbenchShell({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final page = ref.watch(shellPageProvider);
    return Scaffold(
      body: Column(
        children: [
          const TitleBar(),
          Expanded(
            child: Row(
              children: [
                const AppRail(),
                const VerticalDivider(width: shellDividerWidth),
                // IndexedStack 保住各页的选中态与滚动位置
                Expanded(child: IndexedStack(index: page.index, children: const [AgentsPage(), DevicesPage(), SettingsPage()])),
              ],
            ),
          ),
          const StatusBar(),
        ],
      ),
    );
  }
}
