// DSH 工具改动的 diff 来源：edit 的 tool/result 自带 diffs；新建文件不带，要用调用入参里的全文补
import 'package:fleet/state/dsh_timeline.dart';
import 'package:fleet/state/timeline.dart';
import 'package:flutter_test/flutter_test.dart';

void _write(DshTimeline timeline, {String result = '已创建', bool failed = false}) {
  timeline.applyEvent({
    'type': 'tool/call',
    'seq': 1,
    'data': {'callId': 'c1', 'name': 'write', 'arguments': '{"file_path":"a.md","content":"# 你好\\n"}'},
  });
  timeline.applyEvent({
    'type': 'tool/result',
    'seq': 2,
    'data': {
      'message': {
        'toolCallId': 'c1',
        'isError': failed,
        'content': [
          {'type': 'text', 'text': result},
        ],
      },
      'meta': {'operation': 'create', 'path': '/w/a.md', 'diffs': []},
    },
  });
}

TimelineItem _tool(DshTimeline timeline) => timeline.projection.entries.whereType<ItemEntry>().single.item;

void main() {
  test('新建文件的 tool/result 没有 diffs：用调用入参里的全文补一个新增 diff', () {
    final timeline = DshTimeline();
    _write(timeline);
    final tool = _tool(timeline);
    expect(tool.toolName, 'Write');
    expect(tool.title, 'a.md');
    expect(tool.status, ItemStatus.done);
    expect(tool.diff?.path, '/w/a.md');
    expect(tool.diff?.oldText, '');
    expect(tool.diff?.newText, '# 你好\n');
  });

  test('写入失败不补 diff', () {
    final timeline = DshTimeline();
    _write(timeline, result: '权限不足', failed: true);
    expect(_tool(timeline).status, ItemStatus.failed);
    expect(_tool(timeline).diff, isNull);
  });

  test('不是新建（如覆盖写）不补 diff，宿主给了 diffs 时以宿主为准', () {
    final timeline = DshTimeline();
    timeline.applyEvent({
      'type': 'tool/call',
      'seq': 1,
      'data': {'callId': 'c1', 'name': 'write', 'arguments': '{"file_path":"a.md","content":"x"}'},
    });
    timeline.applyEvent({
      'type': 'tool/result',
      'seq': 2,
      'data': {
        'message': {'toolCallId': 'c1'},
        'meta': {'operation': 'overwrite', 'path': '/w/a.md', 'diffs': []},
      },
    });
    expect(_tool(timeline).diff, isNull);

    final edited = DshTimeline();
    edited.applyEvent({
      'type': 'tool/call',
      'seq': 1,
      'data': {'callId': 'c2', 'name': 'edit', 'arguments': '{"file_path":"a.md","old_string":"a","new_string":"b"}'},
    });
    edited.applyEvent({
      'type': 'tool/result',
      'seq': 2,
      'data': {
        'message': {'toolCallId': 'c2'},
        'meta': {
          'path': '/w/a.md',
          'diffs': [
            {'path': '/w/a.md', 'oldText': 'a', 'newText': 'b'},
          ],
        },
      },
    });
    expect(_tool(edited).diff?.newText, 'b');
  });
}
