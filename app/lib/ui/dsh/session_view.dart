import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../client/dto_dsh.dart';
import '../../client/sse.dart' show SseStatus;
import '../../state/app_state.dart';
import '../../state/dsh_projection.dart';
import '../../state/dsh_state.dart';
import '../../state/prefs.dart';
import '../../state/turn_groups.dart';
import '../agents/capsules.dart';
import '../agents/list_groups.dart';
import '../agents/session_scaffold.dart';
import '../agents/turn_rows.dart';
import '../common/composer.dart';
import '../common/guard.dart';
import '../common/queue_chip.dart';
import 'dsh_picker_labels.dart';
import 'dsh_pickers.dart';
import 'dsh_skill_picker.dart';

// 标题 / 模型 / 重命名 / 详情 / 归档都在外壳标题栏；这里只有横幅、时间线、输入区与底注
class DshSessionView extends ConsumerStatefulWidget {
  const DshSessionView({required this.sessionId, super.key});

  final String sessionId;

  @override
  ConsumerState<DshSessionView> createState() => _DshSessionViewState();
}

class _DshSessionViewState extends ConsumerState<DshSessionView> with SessionInput {
  @override
  void initState() {
    super.initState();
    bindDraft(widget.sessionId);
  }

  Future<void> _send() async {
    final text = inputController.text.trim();
    if (text.isEmpty) return;
    await send(() => ref.read(dshSessionProvider(widget.sessionId).notifier).prompt(text));
  }

  Future<void> _retry(TurnGroup group) async {
    final text = group.user?.text.trim() ?? '';
    if (text.isEmpty) return;
    await send(() => ref.read(dshSessionProvider(widget.sessionId).notifier).prompt(text), clearInput: false);
  }

  // 回合 → 行：与外部 Agent 对话页同构（用户气泡、可见条目、过程摘要折叠、统计脚注、操作行只挂最后一条回复、失败重试）
  List<Widget> _rows(List<TurnGroup> groups, bool running) => buildTurnRows(
    groups,
    conversationId: widget.sessionId,
    running: running,
    onRespond: (_, _) {},
    onRetry: _retry,
  );

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(dshSessionProvider(widget.sessionId));
    if (state == null || state.projection == null) {
      return sessionLoadingOrFatal(state?.fatal, () => ref.invalidate(dshSessionProvider(widget.sessionId)));
    }
    final projection = state.projection!;
    final entries = projection.entries;
    final running = projection.running;
    final modelCatalog = ref.watch(dshModelsProvider).value;
    final permissionCatalog = ref.watch(dshPermissionsProvider).value;
    final groups = groupTurns(entries, conversationRunning: running);
    final rows = _rows(groups, running);
    final todos = groups.lastOrNull?.todos;
    final efforts = dshEffortsFor(modelCatalog, projection.modelRef);
    final appState = ref.watch(appStateProvider).value;
    final location = captionLocation(appState, workingDirectory: projection.workingDirectory);
    return SessionScaffold(
      offline: state.sseStatus == SseStatus.offline,
      notice: state.notice,
      rows: rows,
      snap: snap,
      running: running,
      todos: todos,
      caption: '本机 · $location',
      composer: _ComposerArea(
        controller: inputController,
        projection: projection,
        permissionCatalog: permissionCatalog,
        running: running,
        enterSends: ref.watch(prefsProvider.select((prefs) => prefs.enterSends)),
        onSend: _send,
        onCancel: () => guardApi(context, () => ref.read(dshSessionProvider(widget.sessionId).notifier).cancel()),
        onPermission: (anchor) => pickDshPermissionFlow(context, ref, widget.sessionId, anchor),
        onSkill: (anchor) => pickDshSkillFlow(context, widget.sessionId, anchor, inputController),
        effortLabel: efforts.isEmpty ? null : dshEffortLabel(modelCatalog, projection.modelRef),
        onEffort: efforts.isEmpty ? null : (anchor) => pickDshEffortFlow(context, ref, widget.sessionId, anchor),
        onWithdrawQueue: () => guardApi(context, () => ref.read(dshSessionProvider(widget.sessionId).notifier).clearQueue()),
      ),
    );
  }
}

/// DSH 输入区：排队 chip + 输入框（底行：权限胶囊｜思考深度胶囊 + 发送），与时间线同宽（720）居中
class _ComposerArea extends StatelessWidget {
  const _ComposerArea({
    required this.controller,
    required this.projection,
    required this.permissionCatalog,
    required this.running,
    required this.enterSends,
    required this.onSend,
    required this.onCancel,
    required this.onPermission,
    required this.onSkill,
    required this.onWithdrawQueue,
    this.effortLabel,
    this.onEffort,
  });

  final TextEditingController controller;
  final DshProjection projection;
  final DshPermissionCatalog? permissionCatalog;
  final bool running;
  final bool enterSends;
  final VoidCallback onSend;
  final VoidCallback onCancel;
  final void Function(Rect anchor) onPermission;
  final void Function(Rect anchor) onSkill;
  final VoidCallback onWithdrawQueue;
  final String? effortLabel;
  final void Function(Rect anchor)? onEffort;

  @override
  Widget build(BuildContext context) {
    final preset = projection.permissionPreset ?? permissionCatalog?.defaultPreset;
    final showPermission = projection.permissionPreset != null || (permissionCatalog?.options.isNotEmpty ?? false);
    final effortLabel = this.effortLabel;
    final onEffort = this.onEffort;
    return ComposerShell(
      above: [if (projection.queue.isNotEmpty) QueueChip(count: projection.queue.length, onWithdraw: onWithdrawQueue)],
      child: PromptComposer(
              controller: controller,
              running: running,
              enterSends: enterSends,
              onSend: onSend,
              onCancel: onCancel,
              leading: showPermission
                  ? SessionCapsule(
                      icon: Icons.shield_outlined,
                      label: dshPermissionLabel(permissionCatalog, projection.permissionPreset),
                      onPressed: running || permissionCatalog == null ? null : onPermission,
                      dangerous: dshDangerousPresets.contains(preset),
                    )
                  : null,
              trailing: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  SessionCapsule(icon: Icons.auto_awesome_outlined, label: '技能', onPressed: onSkill),
                  if (effortLabel != null && onEffort != null) ...[
                    const SizedBox(width: 6),
                    SessionCapsule(icon: Icons.psychology_outlined, label: effortLabel, onPressed: running ? null : onEffort),
                  ],
                ],
              ),
              hint: '给 DSH 发消息…',
            ),
    );
  }
}
