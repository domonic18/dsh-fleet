import 'dart:convert';

import '../client/dto_dsh.dart';
import 'timeline.dart';

// DSH 事件体解析辅助：把宿主形状转成时间线卡片需要的字段（形状均经 0.3.0-rc.4 实证，残留防御性兜底）

Map<String, dynamic> asMap(dynamic raw) => raw is Map ? Map<String, dynamic>.from(raw) : <String, dynamic>{};

int? intOf(dynamic raw) => raw is num ? raw.round() : null;

String textOf(dynamic content) {
  if (content is String) return content;
  if (content is! List) return '';
  final buffer = StringBuffer();
  for (final part in content) {
    if (part is Map && part['type'] == 'text' && part['text'] is String) buffer.write(part['text']);
  }
  return buffer.toString();
}

String capText(String text, int limit) => text.length <= limit ? text : '${text.substring(0, limit)}…（已截断）';

const toolNames = {
  'todo_write': 'TodoWrite',
  'write': 'Write',
  'edit': 'Edit',
  'read': 'Read',
  'bash': 'Bash',
  'pwsh': 'Bash',
  'terminal': 'Bash',
  'shell': 'Bash',
  'glob': 'Glob',
  'grep': 'Grep',
  'web_search': 'WebSearch',
  'web_fetch': 'WebFetch',
  'apply_patch': 'MultiEdit',
};

String normalizeToolName(String name) => toolNames[name] ?? name;

Map<String, dynamic>? parseArgs(dynamic raw) {
  if (raw is Map) return Map<String, dynamic>.from(raw);
  if (raw is! String || raw.isEmpty) return null;
  try {
    final decoded = jsonDecode(raw);
    return decoded is Map ? Map<String, dynamic>.from(decoded) : null;
  } catch (_) {
    return null;
  }
}

String? _pickArg(Map<String, dynamic>? args, List<String> keys) {
  if (args == null) return null;
  for (final key in keys) {
    final value = args[key];
    if (value is String && value.isNotEmpty) return value;
  }
  return null;
}

String toolTitle(String name, String? rawArgs) {
  final args = parseArgs(rawArgs);
  final candidate = switch (name) {
    'write' || 'edit' || 'read' => _pickArg(args, ['file_path', 'path']),
    'bash' || 'pwsh' || 'terminal' || 'shell' => _pickArg(args, ['command']),
    'glob' || 'grep' => _pickArg(args, ['pattern']),
    'web_search' => _pickArg(args, ['query']),
    'web_fetch' => _pickArg(args, ['url']),
    'apply_patch' => _pickArg(args, ['path']) ?? '补丁',
    _ => _pickArg(args, ['file_path', 'path', 'command', 'query', 'url', 'pattern']),
  };
  if (candidate == null) return name;
  final line = candidate.split('\n').first.trim();
  return line.length > 100 ? '${line.substring(0, 100)}…' : line;
}

// meta.diffs 每 hunk 一条（同文件多 hunk 合并成一个 DiffInfo；apply_patch 多文件只取首个文件）
DiffInfo? diffFromMeta(dynamic meta) {
  final diffs = meta is Map ? meta['diffs'] : null;
  if (diffs is! List || diffs.isEmpty) return null;
  final entries = diffs.whereType<Map>().map(Map<String, dynamic>.from).toList();
  if (entries.isEmpty) return null;
  final path = entries.first['path'];
  if (path is! String || path.isEmpty) return null;
  final same = entries.where((entry) => entry['path'] == path);
  final oldText = same
      .map((entry) => entry['oldText'] is String ? entry['oldText'] as String : '')
      .where((text) => text.isNotEmpty)
      .join('\n');
  final newText = same.map((entry) => entry['newText'] is String ? entry['newText'] as String : '').join('\n');
  return DiffInfo(path: path, oldText: capText(oldText, 20000), newText: capText(newText, 20000));
}

// 宿主 0.3.0-rc.4 对「新建文件」不给 diffs（meta 只有 operation: create + path）：用调用入参里的全文补一个新增 diff
DiffInfo? createdFileDiff(Map<String, dynamic> meta, Map<String, dynamic>? args) {
  if (meta['operation'] != 'create') return null;
  final path = meta['path'];
  final content = args?['content'];
  if (path is! String || path.isEmpty || content is! String || content.isEmpty) return null;
  return DiffInfo(path: path, oldText: '', newText: capText(content, 20000));
}

String describeError(dynamic error) {
  if (error is Map) {
    for (final key in ['message', 'reason', 'name']) {
      final value = error[key];
      if (value is String && value.isNotEmpty) return value;
    }
  }
  return error is String ? error : jsonEncode(error);
}

TurnStatus turnStatus(String kind) => switch (kind) {
  'completed' || 'forked' => TurnStatus.ok,
  'aborted' => TurnStatus.cancelled,
  'interrupted' => TurnStatus.interrupted,
  'error' || 'blocked' || 'max-tokens' => TurnStatus.error,
  _ => TurnStatus.ok,
};

// 兼容直接 {provider,model} 与外层包 next/lastUsed/selected 两种形状
DshModelRef? modelRefFrom(dynamic raw) {
  if (raw is! Map) return null;
  for (final candidate in [raw['next'], raw['lastUsed'], raw['selected'], raw]) {
    if (candidate is! Map) continue;
    final provider = candidate['provider'];
    final model = candidate['model'];
    if (provider is String && provider.isNotEmpty && model is String && model.isNotEmpty) {
      final effort = candidate['reasoningEffort'];
      return DshModelRef(
        provider: provider,
        model: model,
        reasoningEffort: effort is String && effort.isNotEmpty ? effort : null,
      );
    }
  }
  return null;
}
