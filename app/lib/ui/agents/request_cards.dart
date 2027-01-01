import 'dart:convert';

import 'package:material_ui/material_ui.dart';

import '../../state/timeline.dart';
import '../common/widgets.dart';

typedef RespondCallback = void Function(String requestId, Map<String, dynamic> decision);

/// 应答出处：谁在哪个通道处理了这条请求（IM 通道文字应答后由服务端标注）
String? _resolvedNote(TimelineItem item) {
  final resolvedBy = item.resolvedBy;
  if (resolvedBy == null) return null;
  final channel = resolvedBy['channel'];
  if (channel is! String || channel.isEmpty) return null;
  final sender = resolvedBy['senderName'] ?? resolvedBy['senderId'];
  final who = sender is String && sender.isNotEmpty ? sender : 'IM';
  return '由 $who 在${imChannelLabel(channel)}里应答';
}

class ApprovalCard extends StatelessWidget {
  const ApprovalCard(this.item, {required this.onRespond, super.key});

  final TimelineItem item;
  final RespondCallback onRespond;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final pending = item.status == ItemStatus.pending;
    final requestId = item.requestId;
    if (!pending || requestId == null) {
      final decision = item.decision;
      final label = decision == null
          ? itemStatusLabel(item.status)
          : (decision['label'] as String? ?? itemStatusLabel(item.status));
      final note = _resolvedNote(item);
      return BannerCard(
        icon: Icons.verified_user_outlined,
        title: item.title ?? '审批',
        body: item.detail,
        trailing: Text(note == null ? label : '$label · $note', style: theme.textTheme.labelSmall),
      );
    }
    final options = item.options ?? const [];
    return AccentCard(
      accent: theme.colorScheme.primary,
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(Icons.verified_user_outlined, size: 18, color: theme.colorScheme.primary),
                const SizedBox(width: 8),
                Expanded(child: Text(item.title ?? '请求审批', style: theme.textTheme.titleSmall)),
                StatusChip.item(item.status),
              ],
            ),
            if (item.detail != null && item.detail!.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 6),
                child: SelectableText(item.detail!, style: theme.textTheme.bodySmall),
              ),
            if (item.input != null && item.input!.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 6),
                child: SelectableText(
                  item.input!,
                  style: theme.textTheme.bodySmall?.copyWith(
                    fontFamily: 'monospace',
                    color: theme.colorScheme.onSurface,
                  ),
                ),
              ),
            const SizedBox(height: 10),
            Wrap(
              spacing: 8,
              children: [
                for (final option in options)
                  FilledButton.tonal(
                    onPressed: () => onRespond(requestId, {'optionId': option['id']}),
                    child: Text(option['label'] as String? ?? option['id'] as String? ?? ''),
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class QuestionCard extends StatefulWidget {
  const QuestionCard(this.item, {required this.onRespond, super.key});

  final TimelineItem item;
  final RespondCallback onRespond;

  @override
  State<QuestionCard> createState() => _QuestionCardState();
}

class _QuestionCardState extends State<QuestionCard> {
  final _controllers = <String, TextEditingController>{};

  @override
  void dispose() {
    for (final controller in _controllers.values) {
      controller.dispose();
    }
    super.dispose();
  }

  // 输入变化要触发重建，否则提交按钮的可用性永远停在初次 build 的结果
  TextEditingController _controllerFor(String id) {
    return _controllers.putIfAbsent(id, () => TextEditingController()..addListener(_onInput));
  }

  void _onInput() {
    if (mounted) setState(() {});
  }

  bool get _allAnswered {
    final questions = widget.item.questions ?? const [];
    if (questions.isEmpty) return false;
    for (final question in questions) {
      final controller = _controllers[question['id']];
      if (controller == null || controller.text.trim().isEmpty) return false;
    }
    return true;
  }

  void _submit() {
    final requestId = widget.item.requestId;
    if (requestId == null) return;
    final answers = <String, dynamic>{
      for (final question in widget.item.questions ?? const [])
        question['id'] as String: _controllers[question['id']]?.text.trim() ?? '',
    };
    widget.onRespond(requestId, {'answers': answers});
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final item = widget.item;
    final requestId = item.requestId;
    if (item.status != ItemStatus.pending || requestId == null) {
      final answers = JsonEncoder.withIndent('  ').convert(item.answers ?? {});
      final note = _resolvedNote(item);
      return BannerCard(
        icon: Icons.help_outline,
        title: item.title ?? '提问',
        body: note == null ? answers : '$answers\n$note',
        trailing: StatusChip.item(item.status),
      );
    }
    final questions = item.questions ?? const [];
    return AccentCard(
      accent: theme.colorScheme.tertiary,
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(Icons.help_outline, size: 18, color: theme.colorScheme.tertiary),
                const SizedBox(width: 8),
                Expanded(child: Text(item.title ?? 'Agent 提问', style: theme.textTheme.titleSmall)),
                StatusChip.item(item.status),
              ],
            ),
            for (final question in questions)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: _QuestionField(question: question, controller: _controllerFor(question['id'] as String)),
              ),
            const SizedBox(height: 10),
            FilledButton(onPressed: _allAnswered ? _submit : null, child: const Text('提交回答')),
          ],
        ),
      ),
    );
  }
}

class _QuestionField extends StatefulWidget {
  const _QuestionField({required this.question, required this.controller});

  final Map<String, dynamic> question;
  final TextEditingController controller;

  @override
  State<_QuestionField> createState() => _QuestionFieldState();
}

class _QuestionFieldState extends State<_QuestionField> {
  String? _selected;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final header = widget.question['header'] as String?;
    final text = widget.question['question'] as String? ?? '';
    final options = (widget.question['options'] as List?)?.cast<Map<String, dynamic>>();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (header != null && header.isNotEmpty)
          Text(header, style: theme.textTheme.labelSmall?.copyWith(fontWeight: FontWeight.w600)),
        Text(text, style: theme.textTheme.bodySmall),
        if (options == null || options.isEmpty)
          TextField(
            controller: widget.controller,
            style: theme.textTheme.bodySmall,
            decoration: const InputDecoration(isDense: true),
          )
        else
          Wrap(
            spacing: 6,
            children: [
              for (final option in options)
                ChoiceChip(
                  label: Text(option['label'] as String? ?? ''),
                  selected: _selected == option['label'],
                  onSelected: (selected) {
                    setState(() {
                      _selected = selected ? option['label'] as String? : null;
                      widget.controller.text = _selected ?? '';
                    });
                  },
                ),
            ],
          ),
      ],
    );
  }
}
