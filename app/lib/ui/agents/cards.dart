import 'package:material_ui/material_ui.dart';

import '../../state/timeline.dart';
import '../common/widgets.dart';
import 'request_cards.dart';

class TimelineCard extends StatelessWidget {
  const TimelineCard(this.entry, {required this.onRespond, required this.conversationRunning, super.key});

  final TimelineEntry entry;
  final RespondCallback onRespond;
  final bool conversationRunning;

  @override
  Widget build(BuildContext context) {
    return switch (entry) {
      UserEntry(:final text) => _UserBubble(text),
      ItemEntry(:final item) => switch (item.kind) {
        'assistant' => _AssistantBubble(item, conversationRunning: conversationRunning),
        'reasoning' => _ReasoningCard(item),
        'tool' => _ToolCard(item),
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
  const _UserBubble(this.text);

  final String text;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Align(
      alignment: Alignment.centerRight,
      child: Container(
        margin: const EdgeInsets.symmetric(vertical: 6),
        padding: const EdgeInsets.all(10),
        constraints: const BoxConstraints(maxWidth: 560),
        decoration: BoxDecoration(color: scheme.primaryContainer, borderRadius: BorderRadius.circular(10)),
        child: SelectableText(text),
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
        padding: const EdgeInsets.all(10),
        constraints: const BoxConstraints(maxWidth: 640),
        decoration: BoxDecoration(
          color: scheme.surfaceContainerHighest,
          borderRadius: BorderRadius.circular(10),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (running && text.isEmpty)
              Text('思考中…', style: TextStyle(color: scheme.outline, fontStyle: FontStyle.italic))
            else
              SelectableText(text),
            if (running && text.isNotEmpty) const Text('▌', style: TextStyle(fontSize: 12)),
            if (failed)
              Padding(
                padding: const EdgeInsets.only(top: 4),
                child: StatusChip(item.status),
              ),
          ],
        ),
      ),
    );
  }
}

class _ReasoningCard extends StatelessWidget {
  const _ReasoningCard(this.item);

  final TimelineItem item;

  @override
  Widget build(BuildContext context) {
    return Card(
      margin: const EdgeInsets.symmetric(vertical: 4),
      child: ExpansionTile(
        title: const Text('推理过程', style: TextStyle(fontSize: 13)),
        dense: true,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
            child: SelectableText(
              item.text ?? '',
              style: TextStyle(fontSize: 13, color: Theme.of(context).colorScheme.outline),
            ),
          ),
        ],
      ),
    );
  }
}

class _ToolCard extends StatelessWidget {
  const _ToolCard(this.item);

  final TimelineItem item;

  @override
  Widget build(BuildContext context) {
    final title = '${item.toolName ?? '工具'}：${item.title ?? ''}';
    return Card(
      margin: const EdgeInsets.symmetric(vertical: 4),
      child: ExpansionTile(
        leading: const Icon(Icons.build, size: 18),
        title: Row(
          children: [
            Expanded(child: Text(title, style: const TextStyle(fontSize: 13), overflow: TextOverflow.ellipsis)),
            StatusChip(item.status),
          ],
        ),
        dense: true,
        children: [
          if (item.input != null && item.input!.isNotEmpty)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text('输入', style: TextStyle(fontSize: 12, color: Colors.grey)),
                  SelectableText(
                    item.input!,
                    style: const TextStyle(fontFamily: 'monospace', fontSize: 12),
                  ),
                ],
              ),
            ),
          if (item.output != null && item.output!.isNotEmpty)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text('输出', style: TextStyle(fontSize: 12, color: Colors.grey)),
                  SelectableText(
                    item.output!,
                    style: const TextStyle(fontFamily: 'monospace', fontSize: 12),
                  ),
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
      color: error ? Colors.red : null,
    );
  }
}
