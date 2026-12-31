import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../state/shell_nav.dart';
import 'sidebar_frame.dart';

const double railWidth = 40;

/// 左侧图标栏（orca 式）：顶部「工作台」「设备」、底部「设置」，侧栏收起时仍在
class AppRail extends ConsumerWidget {
  const AppRail({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final page = ref.watch(shellPageProvider);
    return SizedBox(
      width: railWidth,
      child: Material(
        color: Theme.of(context).colorScheme.surfaceContainerLowest,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 6),
          child: Column(
            children: [
              SidebarIconButton(
                icon: Icons.forum_outlined,
                tooltip: '工作台',
                highlighted: page == ShellPage.agents,
                onPressed: () => ref.read(shellPageProvider.notifier).select(ShellPage.agents),
              ),
              SidebarIconButton(
                icon: Icons.computer_outlined,
                tooltip: '设备',
                highlighted: page == ShellPage.devices,
                onPressed: () => ref.read(shellPageProvider.notifier).select(ShellPage.devices),
              ),
              const Spacer(),
              SidebarIconButton(
                icon: Icons.settings_outlined,
                tooltip: '设置',
                highlighted: page == ShellPage.settings,
                onPressed: () => ref.read(shellPageProvider.notifier).select(ShellPage.settings),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
