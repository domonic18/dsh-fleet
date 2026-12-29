import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../client/dto_dsh.dart';
import '../../state/dsh_state.dart';
import '../../state/shell_nav.dart';
import '../agents/agent_icons.dart';
import '../common/copy_button.dart';
import '../common/page_frame.dart';
import '../common/settings_kit.dart';
import 'dsh_labels.dart';
import 'dsh_pickers.dart' show dshPermissionLabel;

/// DSH（DeepSeek 原生）设置页（对齐 dsh-Go DSH 配置页）：「模型与 API」的 DeepSeek 原生行与「关于」的 DSH 引擎行推入
class DshSettingsPage extends ConsumerWidget {
  const DshSettingsPage({super.key});

  static Route<void> route() => MaterialPageRoute<void>(builder: (_) => const DshSettingsPage());

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return Scaffold(
      body: Stack(
        children: [
          Positioned.fill(child: _DshSettingsBody(dsh: ref.watch(dshSessionsProvider))),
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

class _DshSettingsBody extends ConsumerWidget {
  const _DshSettingsBody({required this.dsh});

  final AsyncValue<DshState> dsh;

  // 回对话页并打开预选「DeepSeek 原生」的新建对话框；与侧栏「新建对话」同一条触发链。
  // 必须同步 pop：maybePop 的 pop 跑在微任务里，监听方同步 push 的新建对话框会先占栈顶，maybePop 见栈顶变了就放弃
  void _chatWithDsh(BuildContext context, WidgetRef ref) {
    Navigator.of(context).pop();
    ref.read(shellPageProvider.notifier).select(shellPageAgents);
    ref.read(newChatRequestProvider.notifier).request(nativeDsh: true);
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final scheme = Theme.of(context).colorScheme;
    final engine = dsh.value?.engine;
    final info = dsh.value?.engineInfo;
    final version = info?.version;
    final source = info?.source;
    final cliPath = info?.path;
    final heroParts = [dshEngineLabel(engine), ?version, ?source];
    final models = ref.watch(dshModelsProvider);
    final permissions = ref.watch(dshPermissionsProvider);
    final permissionName = permissions.value == null ? null : dshPermissionLabel(permissions.value, null);
    final mono = TextStyle(fontFamily: 'monospace', fontSize: 12.5, color: scheme.onSurfaceVariant);
    return Align(
      alignment: Alignment.topCenter,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: settingsContentMaxWidth),
        child: ListView(
          padding: const EdgeInsets.fromLTRB(24, 64, 24, 40),
          children: [
            PageHero(
              leading: const HeroTile(child: AgentIcon.dsh(size: 40)),
              title: 'DeepSeek 原生',
              subtitle: Row(
                children: [
                  Container(
                    width: 8,
                    height: 8,
                    decoration: BoxDecoration(shape: BoxShape.circle, color: dshEngineColor(context, engine)),
                  ),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      heroParts.join(' · '),
                      style: TextStyle(fontSize: 13, color: scheme.onSurfaceVariant),
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ],
              ),
              trailing: FilledButton(onPressed: dsh.hasError ? null : () => _chatWithDsh(context, ref), child: const Text('用它聊天')),
            ),
            if (engine == 'error')
              Padding(
                padding: const EdgeInsets.only(bottom: 16),
                child: Text(
                  '引擎上次启动失败：请确认本机已安装 dsh 并完成模型凭据配置；下次使用时会自动重试',
                  style: TextStyle(fontSize: 12.5, color: scheme.error),
                ),
              ),
            const SettingsGroupTitle('新对话默认值'),
            SettingsGroupCard(
              footnote: '模型与思考深度在新建对话时即可选择；「默认」就是沿用引擎自己的设置，进入对话后可在头部胶囊单独切换',
              children: [
                SettingsRow(
                  icon: Icons.memory_outlined,
                  title: '模型和思考深度',
                  subtitle: models.when(
                    loading: () => '模型目录加载中…',
                    error: (_, _) => '模型目录不可用，将使用引擎默认模型',
                    data: dshDefaultModelSummary,
                  ),
                ),
                SettingsRow(
                  icon: Icons.shield_outlined,
                  title: '权限模式',
                  subtitle: permissionName == null ? '沿用引擎默认预设；进入对话后可在权限胶囊切换' : '引擎默认（$permissionName）；进入对话后可在权限胶囊切换',
                ),
              ],
            ),
            const SizedBox(height: 28),
            if (version != null) ...[
              SettingsGroupCard(children: [SettingsRow(icon: Icons.info_outline, title: '版本', value: version)]),
              const SizedBox(height: 28),
            ],
            const SettingsGroupTitle('CLI 与路径'),
            SettingsGroupCard(
              footnote: '引擎命令 dsh 按 PATH 自动检测，暂不支持自定义路径',
              children: [
                SettingsRow(
                  icon: Icons.terminal_outlined,
                  title: '程序路径',
                  // PATH 上解析不到 dsh（未安装）时服务端 engineInfo 为空对象
                  subtitle: cliPath == null ? '未在 PATH 上检测到 dsh 命令' : null,
                  subtitleWidget: cliPath == null ? null : SelectableText(cliPath, style: mono),
                  trailing: cliPath == null
                      ? null
                      : Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            if (source != null)
                              Padding(
                                padding: const EdgeInsets.only(right: 2),
                                child: Text(source, style: TextStyle(fontSize: 14, color: scheme.onSurfaceVariant)),
                              ),
                            CopyButton(cliPath, tooltip: '复制路径'),
                          ],
                        ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
