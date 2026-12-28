import 'package:material_ui/material_ui.dart';

import '../../client/dto.dart';
import '../../state/timeline.dart';
import '../common/copy_button.dart';
import '../common/markdown_text.dart';
import '../common/widgets.dart';
import 'attachment_chips.dart';
import 'request_cards.dart';
import 'tool_cards.dart';

class TimelineCard extends StatelessWidget {
  const TimelineCard(
    this.entry, {
    required this.conversationId,
    required this.onRespond,
    required this.conversationRunning,
    super.key,
  });

  final String conversationId;
  final TimelineEntry entry;
  final RespondCallback onRespond;
  final bool conversationRunning;

  @override
  Widget build(BuildContext context) {
    return switch (entry) {
      UserEntry(:final text, :final attachments) => _UserBubble(text, attachments, conversationId: conversationId),
      ItemEntry(:final item) => switch (item.kind) {
        'assistant' => _AssistantBubble(item, conversationRunning: conversationRunning),
        'reasoning' => ReasoningCard(item),
        'tool' => ToolCard(item),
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
                Text(item.kind, style: const TextStyle(fontWeight: FontWeight.bold)),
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

class _UserBubble extends StatelessWidget {
  const _UserBubble(this.text, this.attachments, {required this.conversationId});

  final String text;
  final List<AttachmentMeta> attachments;
  final String conversationId;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Align(
      alignment: Alignment.centerRight,
      child: Container(
        margin: const EdgeInsets.symmetric(vertical: 6),
        padding: const EdgeInsets.fromLTRB(10, 6, 6, 4),
        constraints: const BoxConstraints(maxWidth: 560),
        decoration: BoxDecoration(color: scheme.primaryContainer, borderRadius: BorderRadius.circular(10)),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (attachments.isNotEmpty) AttachmentChips(attachments, conversationId: conversationId),
            if (text.isNotEmpty) SelectableText(text),
            if (text.isNotEmpty) Align(alignment: Alignment.centerRight, child: CopyButton(text, tooltip: '复制消息')),
          ],
        ),
      ),
    );
  }
}

class _AssistantBubble extends StatelessWidget {
  const _AssistantBubble(this.item, {required this.conversationRunning});

  final TimelineItem item;
  final bool conversationRunning;

  @override
  Widget build(BuildContext context) {
    // 快照 finalize 会把进行中条目标成 interrupted，运行与否以 conversation.status 为准
    final running =
        item.status == 'running' || (item.status == 'interrupted' && conversationRunning);
    final failed = !running && (item.status == 'failed' || item.status == 'error' || item.status == 'interrupted');
    final text = item.text ?? '';
    final scheme = Theme.of(context).colorScheme;
    return Align(
      alignment: Alignment.centerLeft,
      child: Container(
        margin: const EdgeInsets.symmetric(vertical: 6),
        padding: const EdgeInsets.fromLTRB(10, 6, 6, 2),
        constraints: const BoxConstraints(maxWidth: 640),
        decoration: BoxDecoration(
          color: scheme.surfaceContainerHighest,
          borderRadius: BorderRadius.circular(10),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (running && text.isEmpty)
              Padding(
                padding: const EdgeInsets.only(bottom: 6),
                child: Text('思考中…', style: TextStyle(color: scheme.outline, fontStyle: FontStyle.italic)),
              )
            else
              MarkdownText(text, streaming: running),
            if (running && text.isNotEmpty) const Text('▌', style: TextStyle(fontSize: 12)),
            if (failed)
              Padding(
                padding: const EdgeInsets.only(top: 4),
                child: StatusChip(item.status),
              ),
            if (text.isNotEmpty)
              Align(alignment: Alignment.centerRight, child: CopyButton(text, tooltip: '复制回复')),
          ],
        ),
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
      color: error ? Colors.red : null,
    );
  }
}
