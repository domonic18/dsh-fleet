import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../client/dto.dart';
import '../../state/agent_install.dart';
import '../../state/app_state.dart';
import '../../state/settings_state.dart';
import '../common/page_frame.dart';
import '../common/settings_kit.dart';
import '../common/widgets.dart';
import '../theme/status_colors.dart';
import 'agent_actions.dart';
import 'agent_icons.dart';
import 'effort_picker.dart';
import 'install_actions.dart';
import 'mode_picker.dart';
import 'model_picker.dart';

/// 单个 Agent 的设置页（对齐 dsh-Go AgentSettingsPage）：对话详情面板「Agent 设置」行推入
class AgentSettingsPage extends ConsumerWidget {
  const AgentSettingsPage({required this.agentId, super.key});

  static Route<void> route(String agentId) => MaterialPageRoute<void>(builder: (_) => AgentSettingsPage(agentId: agentId));

  final String agentId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final directory = ref.watch(agentDirectoryProvider);
    final agent = directory.value?.agents.where((item) => item.id == agentId).firstOrNull;
    final Widget body;
    if (agent == null) {
      body = directory.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (error, _) => EmptyView('目录加载失败：$error', icon: Icons.cloud_off),
        data: (_) => const EmptyView('Agent 不存在', icon: Icons.search_off),
      );
    } else {
      final item = ref.watch(appStateProvider).value?.catalog.where((entry) => entry.id == agentId).firstOrNull;
      body = _SettingsBody(agent: agent, item: item, userIds: directory.value!.userIds, builtinIds: directory.value!.builtinIds);
    }
    return Scaffold(
      body: Stack(
        children: [
          Positioned.fill(child: body),
          Positioned(
            top: 12,
            left: 16,
            child: SafeArea(child: PageBackButton(onTap: () => Navigator.of(context).maybePop())),
          ),
        ],
      ),
    );
  }
}

class _SettingsBody extends ConsumerWidget {
  const _SettingsBody({required this.agent, required this.item, required this.userIds, required this.builtinIds});

  final AgentEntry agent;
  final CatalogItem? item;
  final List<String> userIds;
  final List<String> builtinIds;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final install = ref.watch(agentInstallsProvider)[agent.id];
    final installing = install?.running ?? false;
    final available = item?.available ?? false;
    final installable = item?.installable ?? false;
    final userManaged = userIds.contains(agent.id);
    final builtin = builtinIds.contains(agent.id);
    // 默认值选择菜单不继承条目现有默认，避免「默认」项误标生效值
    final catalog = CatalogItem(
      id: agent.id,
      kind: agent.kind,
      label: agent.label,
      available: available,
      installable: installable,
      permissionModes: item?.permissionModes ?? permissionModesByKind[agent.kind] ?? const [],
      efforts: item?.efforts ?? effortLevelsByKind[agent.kind] ?? const [],
      models: agent.models,
    );
    final status = installing ? '安装中…' : (available ? '可用' : '未检测到 CLI');
    final statusColor = installing ? scheme.primary : (available ? AppStatusColors.of(context).ok : scheme.error);
    final showDefaults = agent.kind != acpKind;
    final version = item?.version;
    final kindLabel = agentKindLabels[agent.kind] ?? agent.kind;
    final command = [agent.command, ...agent.args].join(' ');

    Future<void> pickModel(Rect anchor) async {
      final selection = await showModelPicker(context, anchor: anchor, agent: catalog, current: agent.defaultModel);
      if (selection == null || selection == (agent.defaultModel ?? '') || !context.mounted) return;
      await saveAgentDefaults(context, ref, agent, model: selection);
    }

    Future<void> pickEffort(Rect anchor) async {
      final selection = await showEffortPicker(
        context,
        anchor: anchor,
        agent: catalog,
        current: agent.defaultEffort,
        subtitle: catalog.label,
        defaultNote: '不指定，沿用 CLI 默认',
      );
      if (selection == null || selection == (agent.defaultEffort ?? '') || !context.mounted) return;
      await saveAgentDefaults(context, ref, agent, effort: selection);
    }

    Future<void> pickMode(Rect anchor) async {
      final selection = await showModePicker(context, anchor: anchor, agent: catalog, current: agent.defaultPermissionMode);
      if (selection == null || selection == (agent.defaultPermissionMode ?? '') || !context.mounted) return;
      await saveAgentDefaults(context, ref, agent, mode: selection);
    }

    Future<void> remove() async {
      final removed = await removeAgentFlow(context, ref, agent, builtin: builtin);
      if (removed && context.mounted) Navigator.of(context).pop();
    }

    return Align(
      alignment: Alignment.topCenter,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: settingsContentMaxWidth),
        child: ListView(
          padding: const EdgeInsets.fromLTRB(24, 64, 24, 40),
          children: [
            PageHero(
              leading: AgentIcon(agentId: agent.id, kind: agent.kind, size: 56),
              title: agent.label,
              subtitle: Row(
                children: [
                  Container(
                    width: 8,
                    height: 8,
                    decoration: BoxDecoration(shape: BoxShape.circle, color: statusColor),
                  ),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      '$status · $kindLabel · ${agent.id}',
                      style: TextStyle(fontSize: 13, color: scheme.onSurfaceVariant),
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ],
              ),
              trailing: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  InstallProgressGlyph(agentId: agent.id, label: agent.label, progress: install),
                  if (!available && installable && !installing)
                    Padding(
                      padding: const EdgeInsets.only(left: 4),
                      child: FilledButton.tonal(
                        onPressed: () => installAgentWithNotice(context, ref, catalog),
                        child: const Text('安装'),
                      ),
                    ),
                ],
              ),
            ),
            if (!available && !installable && !installing)
              Padding(
                padding: const EdgeInsets.only(bottom: 16),
                child: Text(
                  '未检测到启动命令；请先安装 CLI，或在下方「编辑配置」里指定可执行文件路径',
                  style: TextStyle(fontSize: 12.5, color: scheme.onSurfaceVariant),
                ),
              ),
            if (showDefaults) ...[
              const SettingsGroupTitle('新对话默认值'),
              SettingsGroupCard(
                footnote: '仅影响之后新建的对话；已有对话可在头部胶囊单独覆盖',
                children: [
                  SettingsRow(
                    icon: Icons.memory_outlined,
                    title: '模型',
                    value: agent.defaultModel?.isNotEmpty == true ? agent.defaultModel! : '默认',
                    onTapAnchor: pickModel,
                  ),
                  if (catalog.efforts.isNotEmpty)
                    SettingsRow(
                      icon: Icons.psychology_outlined,
                      title: '思考深度',
                      value: agent.defaultEffort?.isNotEmpty == true ? effortLabel(agent.defaultEffort!) : '默认',
                      onTapAnchor: pickEffort,
                    ),
                  if (catalog.permissionModes.isNotEmpty)
                    SettingsRow(
                      icon: Icons.shield_outlined,
                      title: '权限模式',
                      value: agent.defaultPermissionMode?.isNotEmpty == true ? agent.defaultPermissionMode! : '默认',
                      onTapAnchor: pickMode,
                    ),
                ],
              ),
              const SizedBox(height: 24),
            ],
            const SettingsGroupTitle('配置'),
            SettingsGroupCard(
              children: [
                SettingsRow(icon: Icons.category_outlined, title: '类型', value: '$kindLabel · ${agent.id}'),
                SettingsRow(
                  icon: Icons.terminal_outlined,
                  title: '启动命令',
                  subtitleWidget: SelectableText(
                    command,
                    style: TextStyle(fontFamily: 'monospace', fontSize: 12.5, color: scheme.onSurfaceVariant),
                  ),
                ),
                if (version != null && version.isNotEmpty)
                  SettingsRow(icon: Icons.info_outline, title: '版本', value: version),
                SettingsRow(
                  icon: Icons.edit_outlined,
                  title: '编辑配置',
                  onTap: () => editAgentFlow(context, ref, agent),
                ),
                if (userManaged)
                  SettingsRow(
                    icon: builtin ? Icons.restore : Icons.delete_outline,
                    title: builtin ? '恢复默认' : '删除 Agent',
                    destructive: !builtin,
                    onTap: remove,
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
