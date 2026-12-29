import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../state/app_state.dart';
import '../../state/dsh_state.dart';
import '../../state/shell_nav.dart';
import '../common/widgets.dart';
import '../shell/sidebar_frame.dart';
import 'agent_config_section.dart';
import 'appearance_section.dart';
import 'model_config_section.dart';

/// 设置页（dsh-Go 式两栏）：左侧栏骨架里放「返回应用」+ 分区菜单，右侧内容区；IndexedStack 保住各分区状态。
/// 分区走 settingsSectionProvider（单 Agent 设置走 agents/agent_settings_page 独立页）。
class SettingsPage extends ConsumerWidget {
  const SettingsPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final section = ref.watch(settingsSectionProvider);
    return Row(
      children: [
        SidebarScaffold(
          header: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const SizedBox(height: 8),
              SidebarNavRow(
                icon: Icons.arrow_back_rounded,
                selectedIcon: Icons.arrow_back_rounded,
                label: '返回应用',
                selected: false,
                onTap: () => ref.read(shellPageProvider.notifier).select(shellPageAgents),
              ),
              const SidebarHairline(),
            ],
          ),
          child: _SettingsNav(
            index: section,
            onSelect: (index) => ref.read(settingsSectionProvider.notifier).select(index),
          ),
        ),
        const VerticalDivider(width: 1),
        Expanded(
          child: IndexedStack(
            index: section,
            children: const [AgentConfigSection(), ModelConfigSection(), AppearanceSection(), _AboutSection()],
          ),
        ),
      ],
    );
  }
}

class _SettingsNav extends StatelessWidget {
  const _SettingsNav({required this.index, required this.onSelect});

  final int index;
  final ValueChanged<int> onSelect;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SectionLabel('设置'),
        SidebarNavRow(
          icon: Icons.smart_toy_outlined,
          selectedIcon: Icons.smart_toy,
          label: 'Agent 配置',
          selected: index == settingsSectionAgents,
          onTap: () => onSelect(settingsSectionAgents),
        ),
        SidebarNavRow(
          icon: Icons.memory_outlined,
          selectedIcon: Icons.memory,
          label: '模型配置',
          selected: index == settingsSectionModels,
          onTap: () => onSelect(settingsSectionModels),
        ),
        SidebarNavRow(
          icon: Icons.palette_outlined,
          selectedIcon: Icons.palette,
          label: '外观',
          selected: index == settingsSectionAppearance,
          onTap: () => onSelect(settingsSectionAppearance),
        ),
        SidebarNavRow(
          icon: Icons.info_outlined,
          selectedIcon: Icons.info,
          label: '关于',
          selected: index == settingsSectionAbout,
          onTap: () => onSelect(settingsSectionAbout),
        ),
      ],
    );
  }
}

class _AboutSection extends ConsumerWidget {
  const _AboutSection();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final appState = ref.watch(appStateProvider).value;
    final engine = ref.watch(dshSessionsProvider).value?.engine;
    return Align(
      alignment: Alignment.topCenter,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 760),
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
          children: [
            Padding(padding: const EdgeInsets.fromLTRB(4, 8, 4, 8), child: Text('关于', style: theme.textTheme.titleLarge)),
            Card(
              margin: EdgeInsets.zero,
              child: Column(
                children: [
                  ListTile(leading: const Icon(Icons.memory_outlined), title: const Text('DSH 引擎'), subtitle: Text(engine ?? '未连接')),
                  const Divider(height: 1),
                  ListTile(
                    leading: const Icon(Icons.folder_outlined),
                    title: const Text('Agent 数据目录'),
                    subtitle: SelectableText(appState?.dataDir ?? '—'),
                  ),
                  const Divider(height: 1),
                  ListTile(
                    leading: const Icon(Icons.home_outlined),
                    title: const Text('默认工作区目录'),
                    subtitle: SelectableText(appState?.home ?? '—'),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
