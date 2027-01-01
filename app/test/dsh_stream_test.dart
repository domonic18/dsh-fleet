import 'package:fleet/state/dsh_timeline.dart';
import 'package:fleet/state/timeline.dart';
import 'package:flutter_test/flutter_test.dart';

import 'dsh_timeline_fixture.dart';

void main() {
  test('流式帧与 durable 事件对账：文本/推理合并，abandoned 撤回条目', () {
    final timeline = DshTimeline();
    timeline.applyStreamFrame({'type': 'start', 'attemptId': 'a1', 'turn': 1, 'step': 1});
    expect(timeline.projection.running, isTrue);
    timeline.applyStreamFrame({
      'type': 'chunk',
      'attemptId': 'a1',
      'chunk': {'type': 'reasoning-delta', 'text': '思'},
    });
    timeline.applyStreamFrame({
      'type': 'chunk',
      'attemptId': 'a1',
      'chunk': {'type': 'text-delta', 'text': '你'},
    });
    timeline.applyStreamFrame({
      'type': 'chunk',
      'attemptId': 'a1',
      'chunk': {'type': 'text-delta', 'text': '好'},
    });
    expect(dshItems(timeline, ItemKind.assistant).single.text, '你好');
    expect(dshItems(timeline, ItemKind.assistant).single.status, ItemStatus.running);
    expect(dshItems(timeline, ItemKind.reasoning).single.text, '思');

    timeline.applyEvent({
      'type': 'assistant/message',
      'seq': 9,
      'time': 100,
      'data': {
        'turn': 1,
        'step': 1,
        'message': {
          'content': [
            {'type': 'reasoning', 'text': '思考'},
            {'type': 'text', 'text': '你好呀'},
          ],
        },
      },
    });
    timeline.applyStreamFrame({
      'type': 'end',
      'attemptId': 'a1',
      'outcome': {'kind': 'committed'},
    });
    final assistants = dshItems(timeline, ItemKind.assistant);
    expect(assistants.length, 1);
    expect(assistants.single.text, '你好呀');
    expect(assistants.single.status, ItemStatus.done);
    expect(assistants.single.finished, isTrue);
    expect(dshItems(timeline, ItemKind.reasoning).single.text, '思考');

    timeline.applyStreamFrame({'type': 'start', 'attemptId': 'a2', 'turn': 2, 'step': 1});
    timeline.applyStreamFrame({
      'type': 'chunk',
      'attemptId': 'a2',
      'chunk': {'type': 'text-delta', 'text': '坏'},
    });
    expect(dshItems(timeline, ItemKind.assistant).length, 2);
    timeline.applyStreamFrame({
      'type': 'end',
      'attemptId': 'a2',
      'outcome': {'kind': 'abandoned'},
    });
    expect(dshItems(timeline, ItemKind.assistant).length, 1);
    expect(
      timeline.projection.entries.whereType<ItemEntry>().any((entry) => entry.item.itemId == 'stream-a-a2'),
      isFalse,
    );
  });
}
