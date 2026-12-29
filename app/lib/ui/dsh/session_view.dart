import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../client/sse.dart' show SseStatus;
import '../../state/dsh_state.dart';
import '../../state/prefs.dart';
import '../common/composer.dart';
import '../common/guard.dart';
import '../common/markdown_text.dart';
import '../common/widgets.dart';
import '../theme/status_colors.dart';

class DshSessionView extends ConsumerStatefulWidget {
  const DshSessionView({required this.sessionId, super.key});

  final String sessionId;

  @override
  ConsumerState<DshSessionView> createState() => _DshSessionViewState();
}

class _DshSessionViewState extends ConsumerState<DshSessionView> {
  final _inputController = TextEditingController();
  final _scrollController = ScrollController();
  int _lastCount = 0;

  @override
  void dispose() {
    _inputController.dispose();
    _scrollController.dispose();
    super.dispose();
  }

  Future<void> _send() async {
    final text = _inputController.text.trim();
    if (text.isEmpty) return;
    _inputController.clear();
    await guardApi(context, () => ref.read(dshSessionProvider(widget.sessionId).notifier).prompt(text));
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(dshSessionProvider(widget.sessionId));
    if (state == null) return const Center(child: CircularProgressIndicator());
    if (state.fatal != null) return EmptyView(state.fatal!, icon: Icons.cloud_off);
    final count = state.events.length + (state.text.isEmpty ? 0 : 1);
    if (count != _lastCount) {
      _lastCount = count;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!_scrollController.hasClients) return;
        final max = _scrollController.position.maxScrollExtent;
        // 几何异常（无限高条目）时别跳：跳到 infinity 会让整列空白且再也滚不回来
        if (!max.isFinite) return;
        _scrollController.jumpTo(max);
      });
    }
    return Column(
      children: [
        _Header(sessionId: widget.sessionId, running: state.running),
        if (state.sseStatus == SseStatus.offline)
          const _Banner(text: '连接已断开，正在重连…', icon: Icons.wifi_off),
        if (state.notice != null) _Banner(text: state.notice!, icon: Icons.campaign_outlined),
        if (state.turnError != null) _Banner(text: state.turnError!, icon: Icons.warning_amber, warning: true),
        Expanded(
          child: state.text.isEmpty && state.events.isEmpty
              ? const EmptyView('发一条消息开始对话', icon: Icons.chat_bubble_outline)
              : ListView(
                  controller: _scrollController,
                  padding: const EdgeInsets.symmetric(vertical: 8),
                  children: [
                    if (state.text.isNotEmpty) ReadingRow(_TextCard(state.text, running: state.running)),
                    if (state.events.isNotEmpty) ReadingRow(_EventsSection(state.events)),
                  ],
                ),
        ),
        Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 720),
            child: PromptComposer(
              controller: _inputController,
              running: state.running,
              enterSends: ref.watch(prefsProvider.select((prefs) => prefs.enterSends)),
              queueOnRunning: false,
              onSend: _send,
              onCancel: () => guardApi(context, () => ref.read(dshSessionProvider(widget.sessionId).notifier).cancel()),
            ),
          ),
        ),
      ],
    );
  }
}

class _Header extends StatelessWidget {
  const _Header({required this.sessionId, required this.running});

  final String sessionId;
  final bool running;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 960),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 10, 16, 6),
          child: Row(
            children: [
              Flexible(
                child: Container(
                  padding: const EdgeInsets.fromLTRB(12, 7, 12, 7),
                  decoration: BoxDecoration(color: scheme.surfaceContainerLow, borderRadius: BorderRadius.circular(14)),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(Icons.psychology_outlined, size: 16, color: scheme.onSurfaceVariant),
                      const SizedBox(width: 8),
                      Flexible(
                        child: Text(
                          sessionId,
                          style: theme.textTheme.bodyMedium?.copyWith(fontFamily: 'monospace', fontWeight: FontWeight.w600),
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                      const SizedBox(width: 8),
                      StatusChip(running ? 'running' : 'idle'),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _Banner extends StatelessWidget {
  const _Banner({required this.text, required this.icon, this.warning = false});

  final String text;
  final IconData icon;
  final bool warning;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final tint = warning ? AppStatusColors.of(context).pending : null;
    return Container(
      width: double.infinity,
      color: tint?.withValues(alpha: 0.12),
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      child: Row(
        children: [
          Icon(icon, size: 18, color: tint),
          const SizedBox(width: 8),
          Expanded(child: Text(text, style: theme.textTheme.bodySmall)),
        ],
      ),
    );
  }
}

// 助手文本不套气泡，与外部 Agent 对话页同风格
class _TextCard extends StatelessWidget {
  const _TextCard(this.text, {required this.running});

  final String text;
  final bool running;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          MarkdownText(text, streaming: running),
          if (running) Text('▌', style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.primary)),
        ],
      ),
    );
  }
}

class _EventsSection extends StatelessWidget {
  const _EventsSection(this.events);

  final List<Map<String, dynamic>> events;

  @override
  Widget build(BuildContext context) {
    return Card(
      margin: const EdgeInsets.symmetric(vertical: 4),
      child: ExpansionTile(
        title: Text('会话事件（${events.length}）', style: Theme.of(context).textTheme.bodyMedium?.copyWith(fontSize: 13)),
        dense: true,
        children: [for (final event in events) _EventCard(event)],
      ),
    );
  }
}

class _EventCard extends StatefulWidget {
  const _EventCard(this.event);

  final Map<String, dynamic> event;

  @override
  State<_EventCard> createState() => _EventCardState();
}

class _EventCardState extends State<_EventCard> {
  bool _expanded = false;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final muted = theme.textTheme.labelSmall?.copyWith(color: theme.colorScheme.onSurfaceVariant);
    final type = widget.event['type'] as String? ?? '?';
    final seq = widget.event['seq'];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        InkWell(
          onTap: () => setState(() => _expanded = !_expanded),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 6, 16, 6),
            child: Row(
              children: [
                Icon(_expanded ? Icons.keyboard_arrow_down : Icons.keyboard_arrow_right, size: 16, color: theme.colorScheme.onSurfaceVariant),
                const SizedBox(width: 4),
                Text(type, style: theme.textTheme.bodySmall?.copyWith(fontFamily: 'monospace')),
                const Spacer(),
                Text('seq $seq', style: muted),
              ],
            ),
          ),
        ),
        // JSON 编码按需做：request/header 类事件体可达数十 KB，全量常驻编码会卡 UI
        if (_expanded)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
            child: JsonCard(widget.event),
          ),
      ],
    );
  }
}
