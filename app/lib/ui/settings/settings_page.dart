import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../state/app_state.dart';
import '../../state/dsh_state.dart';
import '../shell/sidebar_frame.dart';
import 'agent_config_section.dart';
import 'model_config_section.dart';

/// 设置页（dsh-Go 式两栏）：左侧栏骨架里放分区菜单，右侧内容区；IndexedStack 保住各分区状态
class SettingsPage extends ConsumerStatefulWidget {
  const SettingsPage({super.key});

  @override
  ConsumerState<SettingsPage> createState() => _SettingsPageState();
}

class _SettingsPageState extends ConsumerState<SettingsPage> {
  int _section = 0;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        WorkbenchSidebar(
          child: _SettingsNav(index: _section, onSelect: (index) => setState(() => _section = index)),
        ),
        const VerticalDivider(width: 1),
        Expanded(
          child: IndexedStack(
            index: _section,
            children: const [AgentConfigSection(), ModelConfigSection(), _AboutSection()],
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
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
          child: Text('设置', style: theme.textTheme.bodySmall?.copyWith(fontSize: 12.5, fontWeight: FontWeight.w600)),
        ),
        SidebarNavRow(
          icon: Icons.smart_toy_outlined,
          selectedIcon: Icons.smart_toy,
          label: 'Agent 配置',
          selected: index == 0,
          onTap: () => onSelect(0),
        ),
        SidebarNavRow(
          icon: Icons.memory_outlined,
          selectedIcon: Icons.memory,
          label: '模型配置',
          selected: index == 1,
          onTap: () => onSelect(1),
        ),
        SidebarNavRow(
          icon: Icons.info_outlined,
          selectedIcon: Icons.info,
          label: '关于',
          selected: index == 2,
          onTap: () => onSelect(2),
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
