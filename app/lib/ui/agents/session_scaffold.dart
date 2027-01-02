import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../state/drafts.dart';
import '../../state/todo_list.dart';
import '../common/composer_caption.dart';
import '../common/guard.dart';
import '../common/timeline_list.dart';
import '../common/widgets.dart';
import 'todo_bar.dart';

/// 两个会话视图（外部对话 / DSH 会话）共用的骨架：横幅 + 时间线 + TODO 条 + 输入区 + 底注
class SessionScaffold extends StatelessWidget {
  const SessionScaffold({
    required this.offline,
    required this.notice,
    required this.rows,
    required this.snap,
    required this.running,
    required this.composer,
    required this.caption,
    this.todos,
    super.key,
  });

  final bool offline;
  final String? notice;
  final List<Widget> rows;
  final int snap;
  final bool running;
  final List<TodoItem>? todos;
  final Widget composer;
  final String caption;

  @override
  Widget build(BuildContext context) {
    final todos = this.todos;
    return Column(
      children: [
        if (offline) const _Banner('连接已断开，正在重连…', Icons.wifi_off),
        if (notice != null) _Banner(notice!, Icons.campaign_outlined),
        Expanded(
          child: TimelineList(
            rows: rows,
            empty: const EmptyView('发一条消息开始对话', icon: Icons.chat_bubble_outline),
            snap: snap,
          ),
        ),
        if (todos != null)
          Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: readingWidth),
              child: TodoBar(todos, running: running),
            ),
          ),
        composer,
        ComposerCaption(caption),
      ],
    );
  }
}

class _Banner extends StatelessWidget {
  const _Banner(this.text, this.icon);

  final String text;
  final IconData icon;

  @override
  Widget build(BuildContext context) {
    return MaterialBanner(
      content: Text(text, style: Theme.of(context).textTheme.bodySmall),
      leading: Icon(icon, size: 18),
      actions: const [SizedBox.shrink()],
    );
  }
}

/// 流终态（握手 / 帧处理失败）或加载中：终态给「重试」= 重建流
Widget sessionLoadingOrFatal(String? fatal, VoidCallback onRetry) => fatal != null
    ? EmptyView(fatal, icon: Icons.cloud_off, onRetry: onRetry)
    : const Center(child: CircularProgressIndicator());

/// 会话视图共用的输入态：输入框控制器 + 贴底信号（发消息 / 重试时让时间线回到底）
mixin SessionInput<T extends ConsumerStatefulWidget> on ConsumerState<T> {
  final inputController = TextEditingController();
  int _snap = 0;
  String? _draftId;

  int get snap => _snap;

  /// 草稿按会话留着：绑定会话 id 时读回上次没发完的文字，之后每次改动写回（发送清框即丢弃）
  void bindDraft(String id) {
    _draftId = id;
    inputController.text = ref.read(draftsProvider)[id] ?? '';
    inputController.addListener(_saveDraft);
  }

  void _saveDraft() {
    final id = _draftId;
    if (id != null) ref.read(draftsProvider.notifier).set(id, inputController.text);
  }

  @override
  void dispose() {
    inputController.dispose();
    super.dispose();
  }

  /// 发消息 / 重试：先清框并让时间线贴底，再执行 [action]；失败由 guardApi 提示，
  /// 发送失败时把文字还回输入框（草稿不丢）
  Future<void> send(Future<void> Function() action, {bool clearInput = true}) async {
    final text = inputController.text;
    if (clearInput) inputController.clear();
    setState(() => _snap++);
    final sent = await guardApi(context, action);
    if (!sent && clearInput && mounted) inputController.text = text;
  }
}
