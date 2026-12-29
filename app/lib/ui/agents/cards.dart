import 'package:material_ui/material_ui.dart';

import '../../client/dto.dart';
import '../../client/turn_usage.dart';
import '../../state/timeline.dart';
import '../../state/todo_list.dart';
import '../common/copy_button.dart';
import '../common/markdown_text.dart';
import '../common/widgets.dart';
import 'attachment_chips.dart';
import 'list_groups.dart';
import 'request_cards.dart';
import 'todo_card.dart';
import 'tool_cards.dart';

class TimelineCard extends StatelessWidget {
  const TimelineCard(
    this.entry, {
    required this.conversationId,
    required this.onRespond,
    required this.conversationRunning,
    this.usage,
    this.toolCount = 0,
    this.endedAt,
    this.showActions = false,
    super.key,
  });

  final String conversationId;
  final TimelineEntry entry;
  final RespondCallback onRespond;
  final bool conversationRunning;
  // 所属回合的统计（仅回合末尾 assistant 条目传入，由调用方决定挂在哪条）
  final TurnUsage? usage;
  final int toolCount;
  // 回合收尾时刻，同样只挂回合末尾 assistant（最后一条回复显示时间）
  final DateTime? endedAt;
  // 仅回合最后一条助手回复显示操作行（复制/时间/统计），对话流里中间消息不再挂
  final bool showActions;

  @override
  Widget build(BuildContext context) {
    final current = entry;
    final toolItem = current is ItemEntry ? current.item : null;
    final todos = toolItem?.kind == 'tool' && toolItem?.toolName == 'TodoWrite' ? parseTodos(toolItem?.input) : null;
    return switch (entry) {
      UserEntry(:final text, :final attachments) => _UserBubble(text, attachments, conversationId: conversationId),
      TurnEndEntry() => const SizedBox.shrink(),
      ItemEntry(:final item) => switch (item.kind) {
        'assistant' => _AssistantText(
          item,
          conversationRunning: conversationRunning,
          usage: usage,
          toolCount: toolCount,
          endedAt: endedAt,
          showActions: showActions,
        ),
        'reasoning' => ReasoningCard(item),
        'tool' => todos == null ? ToolCard(item) : TodoCard(todos),
        'approval' => ApprovalCard(item, onRespond: onRespond),
        'question' => QuestionCard(item, onRespond: onRespond),
        'error' => _NoticeCard(item.text ?? '', error: true),
        'notice' => _NoticeCard(item.text ?? ''),
        _ => Card(
          margin: const EdgeInsets.symmetric(vertical: 4),
          child: Padding(
            padding: const EdgeInsets.all(8),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(item.kind, style: Theme.of(context).textTheme.titleSmall),
                JsonCard(_itemJson(item)),
              ],
            ),
          ),
        ),
      },
    };
  }
}

Map<String, dynamic> _itemJson(TimelineItem item) => {
  'itemId': item.itemId,
  'kind': item.kind,
  'status': item.status,
  if (item.text != null) 'text': item.text,
  if (item.title != null) 'title': item.title,
  if (item.input != null) 'input': item.input,
  if (item.output != null) 'output': item.output,
};

class _UserBubble extends StatefulWidget {
  const _UserBubble(this.text, this.attachments, {required this.conversationId});

  final String text;
  final List<AttachmentMeta> attachments;
  final String conversationId;

  @override
  State<_UserBubble> createState() => _UserBubbleState();
}

class _UserBubbleState extends State<_UserBubble> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final bubble = Container(
      margin: const EdgeInsets.symmetric(vertical: 6),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      constraints: const BoxConstraints(maxWidth: 560),
      decoration: BoxDecoration(
        color: scheme.secondaryContainer,
        borderRadius: const BorderRadius.all(Radius.circular(16)).copyWith(bottomRight: const Radius.circular(6)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (widget.attachments.isNotEmpty) AttachmentChips(widget.attachments, conversationId: widget.conversationId),
          if (widget.text.isNotEmpty)
            SelectableText(widget.text, style: theme.textTheme.bodyMedium?.copyWith(fontSize: 14)),
        ],
      ),
    );
    // 外层整行右对齐保气泡贴右缘；内层只包按钮与气泡，悬停空白处不触发，按钮占位常驻不引起布局跳动
    return Row(
      mainAxisAlignment: MainAxisAlignment.end,
      children: [
        MouseRegion(
          onEnter: (_) => setState(() => _hovered = true),
          onExit: (_) => setState(() => _hovered = false),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              if (widget.text.isNotEmpty) ...[
                AnimatedOpacity(
                  opacity: _hovered ? 1 : 0,
                  duration: const Duration(milliseconds: 120),
                  child: IgnorePointer(ignoring: !_hovered, child: CopyButton(widget.text, tooltip: '复制消息')),
                ),
                const SizedBox(width: 2),
              ],
              Flexible(child: bubble),
            ],
          ),
        ),
      ],
    );
  }
}

// 助手文本不套气泡，直接铺在页面底色上；操作行只在回合最后一条回复下出现（复制 / 时间 / 统计）
class _AssistantText extends StatelessWidget {
  const _AssistantText(
    this.item, {
    required this.conversationRunning,
    this.usage,
    this.toolCount = 0,
    this.endedAt,
    this.showActions = false,
  });

  final TimelineItem item;
  final bool conversationRunning;
  final TurnUsage? usage;
  final int toolCount;
  final DateTime? endedAt;
  final bool showActions;

  @override
  Widget build(BuildContext context) {
    // 快照 finalize 会把进行中条目标成 interrupted，运行与否以 conversation.status 为准
    final running = item.status == 'running' || (item.status == 'interrupted' && conversationRunning);
    final failed = !running && (item.status == 'failed' || item.status == 'error' || item.status == 'interrupted');
    final text = item.text ?? '';
    final theme = Theme.of(context);
    final muted = theme.textTheme.labelSmall?.copyWith(color: theme.colorScheme.onSurfaceVariant);
    final usage = this.usage;
    final hasActions = showActions && !running && text.isNotEmpty;
    final hasUsage = usage != null && !running;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (running && text.isEmpty)
            Text('思考中…', style: theme.textTheme.bodyMedium?.copyWith(color: theme.colorScheme.outline, fontStyle: FontStyle.italic))
          else
            MarkdownText(text, streaming: running),
          if (running && text.isNotEmpty) Text('▌', style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.primary)),
          if (hasActions || failed || hasUsage)
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Row(
                children: [
                  if (hasActions) ...[
                    Transform.translate(offset: const Offset(-6, 0), child: CopyButton(text, tooltip: '复制回复')),
                    if (endedAt != null) Padding(padding: const EdgeInsets.only(left: 2), child: Text(formatMessageTime(endedAt!), style: muted)),
                  ],
                  const Spacer(),
                  if (hasUsage) ...[
                    Tooltip(
                      message: usage.describe(),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(usage.formatSummary(toolCount), style: muted),
                          Icon(Icons.chevron_right_rounded, size: 14, color: theme.colorScheme.onSurfaceVariant),
                        ],
                      ),
                    ),
                    if (failed) const SizedBox(width: 8),
                  ],
                  if (failed) StatusChip(item.status),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

class _NoticeCard extends StatelessWidget {
  const _NoticeCard(this.text, {this.error = false});

  final String text;
  final bool error;

  @override
  Widget build(BuildContext context) {
    return BannerCard(
      icon: error ? Icons.error_outline : Icons.info_outline,
      title: error ? '出错了' : '提示',
      body: text,
      color: error ? Theme.of(context).colorScheme.error : null,
    );
  }
}
