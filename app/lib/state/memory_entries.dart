/// 机器人记忆条目 = AGENTS.md 中不在围栏代码块里的顶层列表项（`- ` / `* ` / `+ `），
/// 缩进续行并入上一条；偏移量指向原文，增删改只动对应片段、保留文件其余内容
class MemoryEntry {
  const MemoryEntry({required this.text, required this.start, required this.end});

  final String text;
  final int start;
  final int end;
}

const memorySectionTitle = '记忆';
const memoryEntryMaxLength = 500;

final _itemMarker = RegExp(r'^[-*+] ');
final _fence = RegExp(r'^ {0,3}(```|~~~)');

List<MemoryEntry> parseMemoryEntries(String content) {
  final entries = <MemoryEntry>[];
  final buffer = <String>[];
  var fenced = false;
  var offset = 0;
  int? start;
  int? end;
  void close() {
    if (start != null && end != null && buffer.isNotEmpty) {
      entries.add(MemoryEntry(text: buffer.join('\n'), start: start!, end: end!));
    }
    start = null;
    end = null;
    buffer.clear();
  }

  for (final line in content.split('\n')) {
    final lineEnd = offset + line.length;
    if (_fence.hasMatch(line)) {
      close();
      fenced = !fenced;
    } else if (!fenced) {
      if (_itemMarker.hasMatch(line)) {
        close();
        start = offset;
        buffer.add(line.substring(2).trimRight());
        end = lineEnd;
      } else if (start != null && line.trim().isNotEmpty) {
        // 空行不结束条目（惰性续行）；顶格的非列表行才结束
        if (line.startsWith(' ') || line.startsWith('\t')) {
          buffer.add(line.trim());
          end = lineEnd;
        } else {
          close();
        }
      }
    }
    offset = lineEnd + 1;
  }
  close();
  return entries;
}

String _formatItem(String text) {
  final lines = text.split('\n').map((line) => line.trim()).where((line) => line.isNotEmpty).toList();
  return '- ${lines.join('\n  ')}';
}

/// 追加到最后一个条目之后；文件里没有条目时新开「## 记忆」小节
String addMemoryEntry(String content, String text) {
  final item = _formatItem(text);
  final entries = parseMemoryEntries(content);
  if (entries.isEmpty) {
    final base = content.trim().isEmpty ? '' : '${content.trimRight()}\n\n';
    return '$base## $memorySectionTitle\n\n$item\n';
  }
  final last = entries.last;
  final after = content.substring(last.end);
  final rest = after.isEmpty
      ? '\n'
      : after.startsWith('\n')
      ? after
      : '\n$after';
  return '${content.substring(0, last.end)}\n$item$rest';
}

String replaceMemoryEntry(String content, MemoryEntry entry, String text) {
  if (text.trim().isEmpty) return removeMemoryEntry(content, entry);
  return '${content.substring(0, entry.start)}${_formatItem(text)}${content.substring(entry.end)}';
}

// 连条目后的换行一起删，避免留下空行；最后一个条目删掉时「## 记忆」标题也不留
String removeMemoryEntry(String content, MemoryEntry entry) {
  final after = content.substring(entry.end);
  final next = _dropEmptyMemorySection(
    '${content.substring(0, entry.start)}${after.startsWith('\n') ? after.substring(1) : after}',
  );
  return next.trim().isEmpty ? '' : next;
}

/// 「## 记忆」小节删到只剩空白时连标题一起删，不留空壳
String _dropEmptyMemorySection(String content) {
  final lines = content.split('\n');
  final header = lines.indexWhere((line) => line.trim() == '## $memorySectionTitle');
  if (header < 0) return content;
  var index = header + 1;
  while (index < lines.length && lines[index].trim().isEmpty) {
    index++;
  }
  if (index < lines.length && !lines[index].startsWith('#')) return content;
  final tail = header == 0 || index >= lines.length ? <String>[] : [''];
  return [...lines.sublist(0, header), ...tail, ...lines.sublist(index)].join('\n');
}
