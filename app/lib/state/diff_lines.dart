// 行级 LCS；超过 400×400 回退整段替换，避免 O(n·m) 卡顿
import 'dart:math' as math;

const int lcsLineLimit = 400;

enum DiffOp { equal, delete, insert }

class DiffLine {
  const DiffLine(this.op, this.text, {this.oldNo, this.newNo});

  final DiffOp op;
  final String text;
  final int? oldNo;
  final int? newNo;
}

class DiffResult {
  const DiffResult({required this.lines, required this.added, required this.removed});

  final List<DiffLine> lines;
  final int added;
  final int removed;
}

List<String> _lines(String text) {
  if (text.isEmpty) return const [];
  final lines = text.split('\n');
  if (lines.length > 1 && lines.last.isEmpty) lines.removeLast();
  return lines;
}

DiffResult computeDiff(String oldText, String newText) {
  final oldLines = _lines(oldText);
  final newLines = _lines(newText);
  if (oldLines.length > lcsLineLimit || newLines.length > lcsLineLimit) {
    return DiffResult(
      lines: [
        for (var i = 0; i < oldLines.length; i++) DiffLine(DiffOp.delete, oldLines[i], oldNo: i + 1),
        for (var j = 0; j < newLines.length; j++) DiffLine(DiffOp.insert, newLines[j], newNo: j + 1),
      ],
      added: newLines.length,
      removed: oldLines.length,
    );
  }
  final n = oldLines.length;
  final m = newLines.length;
  final table = List<int>.filled((n + 1) * (m + 1), 0);
  int at(int i, int j) => i * (m + 1) + j;
  for (var i = n - 1; i >= 0; i--) {
    for (var j = m - 1; j >= 0; j--) {
      table[at(i, j)] = oldLines[i] == newLines[j]
          ? table[at(i + 1, j + 1)] + 1
          : math.max(table[at(i + 1, j)], table[at(i, j + 1)]);
    }
  }
  final lines = <DiffLine>[];
  var i = 0;
  var j = 0;
  var added = 0;
  var removed = 0;
  while (i < n && j < m) {
    if (oldLines[i] == newLines[j]) {
      lines.add(DiffLine(DiffOp.equal, oldLines[i], oldNo: i + 1, newNo: j + 1));
      i++;
      j++;
    } else if (table[at(i + 1, j)] >= table[at(i, j + 1)]) {
      lines.add(DiffLine(DiffOp.delete, oldLines[i], oldNo: i + 1));
      i++;
      removed++;
    } else {
      lines.add(DiffLine(DiffOp.insert, newLines[j], newNo: j + 1));
      j++;
      added++;
    }
  }
  while (i < n) {
    lines.add(DiffLine(DiffOp.delete, oldLines[i], oldNo: i + 1));
    i++;
    removed++;
  }
  while (j < m) {
    lines.add(DiffLine(DiffOp.insert, newLines[j], newNo: j + 1));
    j++;
    added++;
  }
  return DiffResult(lines: lines, added: added, removed: removed);
}

int _first(Iterable<int?> numbers) {
  for (final number in numbers) {
    if (number != null) return number;
  }
  return 1;
}

String toUnifiedPatch(String path, DiffResult result) {
  final oldCount = result.lines.where((l) => l.op != DiffOp.insert).length;
  final newCount = result.lines.where((l) => l.op != DiffOp.delete).length;
  final firstOld = _first(result.lines.map((l) => l.oldNo));
  final firstNew = _first(result.lines.map((l) => l.newNo));
  final buffer = StringBuffer()
    ..writeln('--- a/$path')
    ..writeln('+++ b/$path')
    ..writeln('@@ -$firstOld,$oldCount +$firstNew,$newCount @@');
  for (final line in result.lines) {
    buffer.writeln(switch (line.op) {
      DiffOp.equal => ' ${line.text}',
      DiffOp.delete => '-${line.text}',
      DiffOp.insert => '+${line.text}',
    });
  }
  return buffer.toString();
}
