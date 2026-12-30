import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../state/app_state.dart';
import '../../state/dsh_state.dart';
import '../../state/prefs.dart';
import '../../state/shell_nav.dart';
import '../common/settings_kit.dart';
import '../common/widgets.dart';
import '../dsh/dsh_labels.dart';
import '../dsh/dsh_settings_page.dart';
import '../shell/sidebar_frame.dart';
import 'agent_config_section.dart';
import 'appearance_section.dart';
import 'mcp_section.dart';
import 'model_config_section.dart';
import 'skill_section.dart';

/// 设置页（dsh-Go 式两栏）：左侧栏骨架里放「返回应用」+ 分区菜单，右侧内容区；IndexedStack 保住各分区状态。
/// 分区走 settingsSectionProvider（单 Agent 设置走 agents/agent_settings_page 独立页）；
/// 「Agent」（Agent 实体管理）与「模型与 API」（模型/API 调用配置）分成两个设置项。
class SettingsPage extends ConsumerWidget {
  const SettingsPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final section = ref.watch(settingsSectionProvider);
    final sidebarCollapsed = ref.watch(prefsProvider.select((prefs) => prefs.sidebarCollapsed));
    return Row(
      children: [
        if (!sidebarCollapsed) ...[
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
        ],
        Expanded(
          child: CollapsedSidebarHost(
            child: IndexedStack(
              index: section,
              children: const [
                AgentConfigSection(),
                ModelConfigSection(),
                McpSection(),
                SkillSection(),
                AppearanceSection(),
                _AboutSection(),
              ],
            ),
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
          label: 'Agent',
          selected: index == settingsSectionAgents,
          onTap: () => onSelect(settingsSectionAgents),
        ),
        SidebarNavRow(
          icon: Icons.api_outlined,
          selectedIcon: Icons.api,
          label: '模型与 API',
          selected: index == settingsSectionModelApi,
          onTap: () => onSelect(settingsSectionModelApi),
        ),
        SidebarNavRow(
          icon: Icons.hub_outlined,
          selectedIcon: Icons.hub,
          label: 'MCP',
          selected: index == settingsSectionMcp,
          onTap: () => onSelect(settingsSectionMcp),
        ),
        SidebarNavRow(
          icon: Icons.auto_awesome_outlined,
          selectedIcon: Icons.auto_awesome,
          label: '技能',
          selected: index == settingsSectionSkills,
          onTap: () => onSelect(settingsSectionSkills),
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
    final appState = ref.watch(appStateProvider).value;
    final dsh = ref.watch(dshSessionsProvider).value;
    final valueStyle = TextStyle(fontSize: 12, height: 1.45, color: Theme.of(context).colorScheme.onSurfaceVariant);
    final version = dsh?.engineInfo?.version;
    final engineLabel = [dshEngineLabel(dsh?.engine), ?version].join(' · ');
    return SettingsPageBody(
      title: '关于',
      children: [
        SettingsGroupCard(
          children: [
            SettingsRow(icon: Icons.memory_outlined, title: 'DSH 引擎', subtitle: engineLabel, onTap: () => Navigator.of(context).push(DshSettingsPage.route())),
            SettingsRow(
              icon: Icons.folder_outlined,
              title: 'Agent 数据目录',
              subtitleWidget: SelectableText(appState?.dataDir ?? '—', style: valueStyle),
            ),
            SettingsRow(
              icon: Icons.home_outlined,
              title: '默认工作区目录',
              subtitleWidget: SelectableText(appState?.home ?? '—', style: valueStyle),
            ),
          ],
        ),
      ],
    );
  }
}
