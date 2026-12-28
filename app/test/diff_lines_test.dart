import 'package:flutter_test/flutter_test.dart';
import 'package:fleet/state/diff_lines.dart';

void main() {
  test('纯新增：Write 场景 old 为空', () {
    final result = computeDiff('', 'a\nb\n');
    expect(result.added, 2);
    expect(result.removed, 0);
    expect(result.lines.map((l) => l.op), everyElement(DiffOp.insert));
    expect(result.lines.map((l) => l.newNo), [1, 2]);
  });

  test('替换：中间一行改动，前后保留为 equal', () {
    final result = computeDiff('a\nb\nc', 'a\nB\nc');
    expect(result.lines.map((l) => l.op), [DiffOp.equal, DiffOp.delete, DiffOp.insert, DiffOp.equal]);
    expect(result.added, 1);
    expect(result.removed, 1);
    expect(result.lines[1].oldNo, 2);
    expect(result.lines[2].newNo, 2);
  });

  test('超过 400 行回退整段替换', () {
    final old = List.generate(401, (i) => 'old$i').join('\n');
    final result = computeDiff(old, old);
    expect(result.added, 401);
    expect(result.removed, 401);
    expect(result.lines.where((l) => l.op == DiffOp.equal), isEmpty);
  });

  test('unified 补丁带文件头与 hunk 范围', () {
    final patch = toUnifiedPatch('a.ts', computeDiff('a\nb\nc', 'a\nB\nc'));
    expect(
      patch,
      '--- a/a.ts\n+++ b/a.ts\n@@ -1,3 +1,3 @@\n a\n-b\n+B\n c\n',
    );
  });
}
