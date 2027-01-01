import 'dart:convert';

import '../client/dto.dart';
import '../client/text_sanitize.dart';
import 'diff_lines.dart';
import 'timeline.dart';
import 'usage_labels.dart';

class ConversationStats {
  const ConversationStats({required this.turns, required this.tools, required this.approvals, required this.questions});

  final int turns;
  final int tools;
  final int approvals;
  final int questions;
}

// 从原始转录统计：turn-start 计回合，item-start 按类型计数（projection 里 notice/error 不算）
ConversationStats summarizeEvents(Iterable<Map<String, dynamic>> transcript) {
  var turns = 0;
  var tools = 0;
  var approvals = 0;
  var questions = 0;
  for (final record in transcript) {
    final event = record['event'];
    if (event is! Map<String, dynamic>) continue;
    switch (event['type']) {
      case 'turn-start':
        turns += 1;
      case 'item-start':
        switch (event['kind']) {
          case 'tool':
            tools += 1;
          case 'approval':
            approvals += 1;
          case 'question':
            questions += 1;
        }
    }
  }
  return ConversationStats(turns: turns, tools: tools, approvals: approvals, questions: questions);
}

String exportMarkdown({
  required ConversationRecord conversation,
  required List<TimelineEntry> entries,
  String? agentLabel,
  String? workspaceName,
  String? defaultModel,
  String? defaultPermissionMode,
}) {
  final buffer = StringBuffer();
  final title = conversation.title.isEmpty ? '新对话' : conversation.title;
  buffer.writeln('# $title\n');
  buffer.writeln('- Agent：${agentLabel ?? conversation.agentId}（${conversation.kind}）');
  buffer.writeln('- 机器人：${workspaceName ?? conversation.workspaceId}');
  buffer.writeln('- 模型：${conversation.model ?? defaultModel ?? '默认'}');
  if (conversation.resolvedModel != null) buffer.writeln('- 实际模型：${conversation.resolvedModel}');
  buffer.writeln('- 权限模式：${conversation.permissionMode ?? defaultPermissionMode ?? '默认'}');
  buffer.writeln('- 状态：${conversation.status}');
  buffer.writeln('- 创建时间：${conversation.createdAt}');
  buffer.writeln('- 更新时间：${conversation.updatedAt}');
  buffer.writeln('- 导出时间：${DateTime.now().toIso8601String()}\n\n---\n');
  var turnTools = 0;
  for (final entry in entries) {
    switch (entry) {
      case UserEntry(:final text, :final fromIm, :final originDetail):
        turnTools = 0;
        final source = fromIm ? ' · 来自${imChannelLabel(originDetail!.channel)}' : '';
        buffer.writeln('## 用户$source\n\n$text\n');
      case ItemEntry(:final item):
        if (item.kind == ItemKind.tool) turnTools += 1;
        buffer.write(_itemBlock(item));
      case TurnEndEntry(:final usage):
        if (usage != null) buffer.writeln('> 统计：${usage.formatSummary(turnTools)}\n');
        turnTools = 0;
    }
  }
  return buffer.toString();
}

String _itemBlock(TimelineItem item) {
  switch (item.kind) {
    case ItemKind.assistant:
      return '## 助手\n\n${item.text ?? ''}\n';
    case ItemKind.reasoning:
      return '> 推理：${_oneLine(item.text ?? '')}\n';
    case ItemKind.tool:
      // 与 DiffCard 一致：有 diff 时它就是输入的可读形态，不再重复贴原始 input
      final detail = switch (item.diff) {
        // 补丁自带结尾换行，围栏内会多出空行
        final diff? => _fence(
          'diff',
          toUnifiedPatch(diff.path, computeDiff(diff.oldText, diff.newText)).replaceFirst(RegExp(r'\n$'), ''),
        ),
        _ when item.input != null && item.input!.isNotEmpty => _fence('json', _truncate(item.input!)),
        _ => null,
      };
      return '### 工具 · ${item.toolName ?? '工具'}：${item.title ?? ''}\n\n'
          '- 状态：${item.status.name}${item.exitCode == null ? '' : '（exit ${item.exitCode}）'}\n'
          '${detail == null ? '' : '\n$detail\n'}'
          '${item.output == null || item.output!.isEmpty ? '' : '\n${_fence('', _truncate(item.output!))}\n'}\n';
    case ItemKind.approval:
      final options = (item.options ?? const [])
          .map((option) => option['label'] ?? option['id'] ?? '')
          .where((label) => label.isNotEmpty);
      final decision = item.decision;
      return '### 审批 · ${item.title ?? ''}\n\n'
          '- 状态：${item.status.name}\n'
          '${options.isEmpty ? '' : '- 选项：${options.join(' / ')}\n'}'
          '- 决定：${decision == null ? '未决定' : (decision['label'] ?? decision['optionId'] ?? '')}\n\n';
    case ItemKind.question:
      final questions = item.questions ?? const [];
      final buffer = StringBuffer(
        '### 提问 · ${questions.firstOrNull?['header'] ?? questions.firstOrNull?['question'] ?? ''}\n\n',
      );
      for (final question in questions) {
        final answers =
            (item.answers?[question['id'] as String? ?? '']?['answers'] as List?)?.cast<String>() ?? const [];
        buffer.writeln('- ${question['question'] ?? ''}：${answers.isEmpty ? '未回答' : answers.join('、')}');
      }
      return '$buffer\n';
    case ItemKind.error:
      return '> 错误：${_oneLine(item.text ?? '')}\n';
    default:
      return '> 提示：${_oneLine(item.text ?? '')}\n';
  }
}

String _oneLine(String text) =>
    text.length > 200 ? '${text.substring(0, 200).replaceAll('\n', ' ')}…' : text.replaceAll('\n', ' ');

String _truncate(String text) => text.length > 4000 ? '${text.substring(0, 4000)}\n…（已截断）' : text;

// 围栏要长于内容里最长的反引号串，否则会把代码块截断
String _fence(String lang, String body) {
  final longest = RegExp(r'`+')
      .allMatches(body)
      .map((match) => match.group(0)!.length)
      .fold(2, (a, b) => a > b ? a : b);
  final fence = '`' * (longest + 1);
  return '$fence$lang\n$body\n$fence';
}

// 两种导出都过一遍打码：Markdown 读的是已清洗的投影，JSON 是原始快照，这里补上
String exportJson(Map<String, dynamic> snapshot) {
  return const JsonEncoder.withIndent('  ').convert({
    'conversation': redactDeep(snapshot['conversation']),
    'events': redactDeep(snapshot['events']),
    'exportedAt': DateTime.now().toIso8601String(),
  });
}

// 文件名只留安全字符：中英文、数字、- _ 空格；空标题回落 conversation
String exportFileName(String title, String extension) {
  final base = title.replaceAll(RegExp(r'[\\/:*?"<>|\x00-\x1f]'), '_').replaceAll(RegExp(r'\s+'), ' ').trim();
  final stamp = DateTime.now().toIso8601String().substring(0, 16).replaceAll(RegExp(r'[-:]'), '');
  return '${base.isEmpty ? 'conversation' : base.substring(0, base.length > 60 ? 60 : base.length)}-$stamp.$extension';
}
