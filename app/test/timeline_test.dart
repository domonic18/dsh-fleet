import 'package:flutter_test/flutter_test.dart';

import 'package:fleet/client/dto.dart';
import 'package:fleet/client/turn_usage.dart';
import 'package:fleet/state/timeline.dart';
import 'package:fleet/state/usage_labels.dart';
import 'package:fleet/ui/common/format.dart';

TimelineItem? byId(Timeline timeline, String id) => timeline.items[id];

void main() {
  group('Timeline', () {
    test('按序投影 user 气泡、assistant delta 累积与 final 覆盖', () {
      final timeline = Timeline();
      timeline.apply({'type': 'user-message', 'text': 'hi'});
      timeline.apply({'type': 'turn-start'});
      timeline.apply({'type': 'item-start', 'itemId': 'a1', 'kind': 'assistant'});
      timeline.apply({'type': 'item-delta', 'itemId': 'a1', 'field': 'text', 'delta': 'Hel'});
      timeline.apply({'type': 'item-delta', 'itemId': 'a1', 'field': 'text', 'delta': 'lo'});
      expect(timeline.turn, ConversationStatus.running);
      expect(timeline.entries[0], isA<UserEntry>().having((e) => e.text, 'text', 'hi'));
      expect((timeline.entries[0] as UserEntry).attachments, isEmpty);
      timeline.apply({
        'type': 'user-message',
        'text': '',
        'attachments': [
          {'id': 'a1', 'name': 'shot.png', 'kind': 'image', 'mimeType': 'image/png', 'size': 11},
          {'id': 'a2', 'name': 'notes.txt', 'kind': 'file', 'mimeType': 'application/octet-stream', 'size': 2},
          'junk',
        ],
      });
      final withAttachments = timeline.entries.last as UserEntry;
      expect(withAttachments.text, '');
      expect(withAttachments.attachments.map((a) => '${a.id}:${a.kind}:${a.isImage}'), ['a1:image:true', 'a2:file:false']);
      expect(formatByteSize(withAttachments.attachments[1].size), '2 B');
      final item = byId(timeline, 'a1');
      expect(item?.kind, ItemKind.assistant);
      expect(item?.text, 'Hello');
      expect(item?.status, ItemStatus.running);
      expect(item?.finished, isFalse);
      timeline.apply({
        'type': 'item-final',
        'itemId': 'a1',
        'patch': {'text': 'Hello!'},
      });
      expect(item?.text, 'Hello!');
      expect(item?.status, ItemStatus.done);
      expect(item?.finished, isTrue);
      timeline.apply({'type': 'turn-end', 'status': 'ok'});
      expect(timeline.turn, ConversationStatus.idle);
    });

    test('item-start 拷贝元字段，item-update 打补丁', () {
      final timeline = Timeline();
      timeline.apply({
        'type': 'item-start',
        'itemId': 't1',
        'kind': 'tool',
        'toolName': 'Bash',
        'title': 'ls',
        'status': 'running',
        'input': '{}',
      });
      timeline.apply({
        'type': 'item-update',
        'itemId': 't1',
        'patch': {'output': 'out', 'title': 'ls -la'},
      });
      final item = byId(timeline, 't1');
      expect(item?.toolName, 'Bash');
      expect(item?.title, 'ls -la');
      expect(item?.input, '{}');
      expect(item?.output, 'out');
      expect(item?.status, ItemStatus.running);
      timeline.apply({
        'type': 'item-final',
        'itemId': 't1',
        'patch': {'status': 'done', 'output': 'out2'},
      });
      expect(item?.status, ItemStatus.done);
      expect(item?.output, 'out2');
      expect(item?.finished, isTrue);
    });

    test('item-final 缺省 status=done，approval 元数据保留', () {
      final timeline = Timeline();
      timeline.apply({
        'type': 'item-start',
        'itemId': 'p1',
        'kind': 'approval',
        'requestId': 'req-1',
        'title': 'Run command',
        'options': [
          {'id': 'allow', 'label': '允许'},
        ],
        'status': 'pending',
      });
      timeline.apply({
        'type': 'item-final',
        'itemId': 'p1',
        'patch': {
          'status': 'resolved',
          'decision': {'optionId': 'allow'},
        },
      });
      final item = byId(timeline, 'p1');
      expect(item?.kind, ItemKind.approval);
      expect(item?.requestId, 'req-1');
      expect(item?.title, 'Run command');
      expect(item?.options, [
        {'id': 'allow', 'label': '允许'},
      ]);
      expect(item?.status, ItemStatus.resolved);
      expect(item?.decision, {'optionId': 'allow'});
      expect(item?.finished, isTrue);
      timeline.apply({
        'type': 'item-final',
        'itemId': 'p-none',
        'patch': {'text': 'x'},
      });
    });

    test('notice/error 条目到达即 finished', () {
      final timeline = Timeline();
      timeline.apply({'type': 'item-start', 'itemId': 'n1', 'kind': 'notice', 'text': 'hello'});
      timeline.apply({'type': 'item-start', 'itemId': 'e1', 'kind': 'error', 'text': 'boom', 'status': 'failed'});
      expect(byId(timeline, 'n1')?.text, 'hello');
      expect(byId(timeline, 'n1')?.finished, isTrue);
      expect(byId(timeline, 'n1')?.status, ItemStatus.running);
      expect(byId(timeline, 'e1')?.text, 'boom');
      expect(byId(timeline, 'e1')?.finished, isTrue);
      expect(byId(timeline, 'e1')?.status, ItemStatus.failed);
    });

    test('turn-end 生成 TurnEndEntry 并携带 usage 与落库时刻', () {
      final timeline = Timeline();
      timeline.apply({'type': 'turn-start'});
      timeline.apply({
        'type': 'turn-end',
        'status': 'ok',
        'usage': {'durationMs': 12000, 'inputTokens': 100, 'outputTokens': 20},
      }, at: DateTime.utc(2026, 12, 23, 12, 30));
      final entry = timeline.entries.single as TurnEndEntry;
      expect(entry.status, TurnStatus.ok);
      expect(entry.usage?.totalTokens, 120);
      expect(entry.usage?.formatDuration(), '12 秒');
      expect(entry.endedAt, DateTime.utc(2026, 12, 23, 12, 30));
      timeline.apply({'type': 'turn-end', 'status': 'cancelled'});
      expect((timeline.entries.last as TurnEndEntry).usage, isNull);
      expect((timeline.entries.last as TurnEndEntry).endedAt, isNull);
    });

    test('input delta 累积，未知条目/事件忽略', () {
      final timeline = Timeline();
      timeline.apply({'type': 'item-start', 'itemId': 't1', 'kind': 'tool', 'input': ''});
      timeline.apply({'type': 'item-delta', 'itemId': 't1', 'field': 'input', 'delta': '{"a":'});
      timeline.apply({'type': 'item-delta', 'itemId': 't1', 'field': 'input', 'delta': '1}'});
      timeline.apply({'type': 'item-delta', 'itemId': 'missing', 'field': 'text', 'delta': 'x'});
      timeline.apply({'type': 'mystery'});
      timeline.apply(null);
      timeline.apply({
        'type': 'item-update',
        'itemId': 'missing',
        'patch': {'status': 'done'},
      });
      timeline.apply({'type': 'item-final', 'itemId': 'missing', 'patch': {}});
      expect(byId(timeline, 't1')?.input, '{"a":1}');
      expect(timeline.entries, hasLength(1));
    });

    // 运行中刷新页面时快照按此回放：进行中的条目只是还没收尾，不能标成中断
    test('finalize 回合仍在跑时保留全部未收尾条目的原状', () {
      final timeline = Timeline();
      timeline.apply({'type': 'turn-start'});
      timeline.apply({'type': 'item-start', 'itemId': 'a1', 'kind': 'assistant'});
      timeline.apply({'type': 'item-delta', 'itemId': 'a1', 'field': 'text', 'delta': 'partial'});
      timeline.apply({'type': 'item-start', 'itemId': 't1', 'kind': 'tool', 'status': 'running'});
      timeline.apply({'type': 'item-start', 'itemId': 'p1', 'kind': 'approval', 'status': 'pending'});
      timeline.apply({'type': 'item-start', 'itemId': 'q1', 'kind': 'question', 'status': 'pending'});
      timeline.finalize(turnLive: true);
      expect(timeline.turn, ConversationStatus.running);
      expect(byId(timeline, 'a1')?.status, ItemStatus.running);
      expect(byId(timeline, 'a1')?.text, 'partial');
      expect(byId(timeline, 'a1')?.finished, isFalse);
      expect(byId(timeline, 't1')?.status, ItemStatus.running);
      expect(byId(timeline, 't1')?.finished, isFalse);
      expect(byId(timeline, 'p1')?.status, ItemStatus.pending);
      expect(byId(timeline, 'p1')?.finished, isFalse);
      expect(byId(timeline, 'q1')?.status, ItemStatus.pending);
      // 服务端补 item-final 后照常收敛
      timeline.apply({'type': 'item-final', 'itemId': 'p1', 'patch': {'status': 'cancelled'}});
      expect(byId(timeline, 'p1')?.status, ItemStatus.cancelled);
      expect(byId(timeline, 'p1')?.finished, isTrue);
    });
  });

  group('replayEvents', () {
    final events = [
      {'type': 'turn-start'},
      {'type': 'item-start', 'itemId': 'p1', 'kind': 'approval', 'status': 'pending'},
    ];

    test('turnLive：pending 审批保持可应答，回合仍在跑', () {
      final timeline = replayEvents(events, turnLive: true);
      expect(timeline.turn, ConversationStatus.running);
      expect(timeline.items['p1']?.status, ItemStatus.pending);
      expect(timeline.items['p1']?.finished, isFalse);
    });

    test('回合已结束：pending 审批收敛成 cancelled', () {
      final timeline = replayEvents(events, turnLive: false);
      expect(timeline.turn, ConversationStatus.idle);
      expect(timeline.items['p1']?.status, ItemStatus.cancelled);
      expect(timeline.items['p1']?.finished, isTrue);
    });
  });

  group('replayRecords', () {
    test('回放带落库时刻的记录：turn-end 得到 endedAt，其余事件照常投影', () {
      final timeline = replayRecords([
        {
          'at': '2026-12-23T12:00:00.000Z',
          'event': {'type': 'user-message', 'text': 'hi'},
        },
        {
          'at': '2026-12-23T12:00:01.000Z',
          'event': {'type': 'turn-start'},
        },
        {
          'at': '2026-12-23T12:00:02.000Z',
          'event': {'type': 'item-start', 'itemId': 'a1', 'kind': 'assistant', 'text': 'ok'},
        },
        {
          'at': '2026-12-23T12:00:03.000Z',
          'event': {
            'type': 'item-final',
            'itemId': 'a1',
            'patch': {'text': 'ok'},
          },
        },
        {
          'at': '2026-12-23T12:30:00.000Z',
          'event': {'type': 'turn-end', 'status': 'ok'},
        },
        'junk',
        {'at': 'not-a-date', 'event': {'type': 'turn-end', 'status': 'ok'}},
      ], turnLive: false);
      expect(timeline.turn, ConversationStatus.idle);
      final ends = timeline.entries.whereType<TurnEndEntry>().toList();
      expect(ends.first.endedAt, DateTime.parse('2026-12-23T12:30:00.000Z').toLocal());
      expect(ends.last.endedAt, isNull);
    });

    test('非法时间串与非字符串 at 忽略', () {
      expect(parseEventTime('2026-12-23T12:00:00.000Z'), DateTime.utc(2026, 12, 23, 12).toLocal());
      expect(parseEventTime(''), isNull);
      expect(parseEventTime('not-a-date'), isNull);
      expect(parseEventTime(123), isNull);
      expect(parseEventTime(null), isNull);
    });
  });

  group('projectEvents', () {
    test('finalize 把未收尾条目标 interrupted/cancelled 并复位 turn', () {
      final result = projectEvents([
        {'type': 'user-message', 'text': 'hello'},
        {'type': 'turn-start'},
        {'type': 'item-start', 'itemId': 'a1', 'kind': 'assistant'},
        {'type': 'item-delta', 'itemId': 'a1', 'field': 'text', 'delta': 'partial'},
        {'type': 'item-start', 'itemId': 't1', 'kind': 'tool', 'toolName': 'Bash', 'status': 'running'},
        {'type': 'item-start', 'itemId': 'p1', 'kind': 'approval', 'status': 'pending'},
        {'type': 'item-start', 'itemId': 'q1', 'kind': 'question', 'status': 'pending'},
        {'type': 'item-start', 'itemId': 'd1', 'kind': 'assistant'},
        {
          'type': 'item-final',
          'itemId': 'd1',
          'patch': {'text': 'done'},
        },
      ]);
      expect(result.turn, ConversationStatus.idle);
      final items = {
        for (final entry in result.entries)
          if (entry is ItemEntry) entry.item.itemId: entry.item,
      };
      expect(items['a1']?.text, 'partial');
      expect(items['a1']?.status, ItemStatus.interrupted);
      expect(items['a1']?.finished, isTrue);
      expect(items['t1']?.status, ItemStatus.interrupted);
      expect(items['t1']?.finished, isTrue);
      expect(items['p1']?.status, ItemStatus.cancelled);
      expect(items['q1']?.status, ItemStatus.cancelled);
      expect(items['d1']?.text, 'done');
      expect(items['d1']?.status, ItemStatus.done);
      expect(items['d1']?.finished, isTrue);
    });

    test('空输入返回空时间线', () {
      final result = projectEvents([]);
      expect(result.entries, isEmpty);
      expect(result.turn, ConversationStatus.idle);
    });
  });

  group('类型化入口', () {
    test('startItem / appendDelta / finishItem / removeItem 不经线格式搭出同一条时间线', () {
      final timeline = Timeline();
      timeline.startTurn();
      timeline.addUserMessage('hi');
      timeline.startItem(itemId: 'a1', kind: ItemKind.assistant);
      timeline.appendDelta('a1', 'Hel');
      timeline.appendDelta('a1', 'lo');
      timeline.startItem(itemId: 't1', kind: ItemKind.tool, toolName: 'Bash', title: 'ls', input: '{}');
      timeline.finishItem('t1', const ItemPatch(status: ItemStatus.done, output: 'ok'));
      timeline.startItem(itemId: 'r1', kind: ItemKind.reasoning, text: '想');
      timeline.removeItem('r1');
      timeline.endTurn(TurnStatus.ok, usage: const TurnUsage(durationMs: 10));
      expect(timeline.turn, ConversationStatus.idle);
      expect(timeline.entries.map((entry) => entry.runtimeType), [UserEntry, ItemEntry, ItemEntry, TurnEndEntry]);
      expect(byId(timeline, 'a1')?.text, 'Hello');
      expect(byId(timeline, 't1')?.toolName, 'Bash');
      expect(byId(timeline, 't1')?.status, ItemStatus.done);
      expect(byId(timeline, 't1')?.finished, isTrue);
      expect(byId(timeline, 'r1'), isNull);
      final end = timeline.entries.last as TurnEndEntry;
      expect(end.status, TurnStatus.ok);
      expect(end.usage?.durationMs, 10);
    });

    test('未知线格式值：种类按 notice、状态记 unknown，不冒充进行中', () {
      final timeline = Timeline();
      timeline.apply({'type': 'item-start', 'itemId': 'x1', 'kind': 'mystery', 'status': 'stuck'});
      expect(byId(timeline, 'x1')?.kind, ItemKind.notice);
      expect(byId(timeline, 'x1')?.status, ItemStatus.unknown);
      timeline.apply({'type': 'item-update', 'itemId': 'x1', 'patch': {'status': 'running'}});
      expect(byId(timeline, 'x1')?.status, ItemStatus.running);
    });
  });

  group('投影清洗', () {
    test('助手文本、工具标题 / 输入 / 输出与 diff 里的凭据打码；用户消息不动', () {
      final timeline = Timeline();
      timeline.addUserMessage('用 sk-ant-api03-abcdefghijklmnopqrstuvwxyz012345 登录');
      timeline.startItem(itemId: 'a1', kind: ItemKind.assistant, text: '好的，key 是 sk-ant-api03-abcdefghijklmnopqrstuvwxyz012345');
      timeline.startItem(
        itemId: 't1',
        kind: ItemKind.tool,
        toolName: 'Bash',
        title: 'curl -H "Authorization: Bearer abcdefghijklmnopqrstuvwxyz012345"',
        input: '{"token":"abc12345xyz"}',
      );
      timeline.finishItem(
        't1',
        const ItemPatch(
          status: ItemStatus.done,
          output: 'ok sk-ant-api03-abcdefghijklmnopqrstuvwxyz012345',
          diff: DiffInfo(path: 'a.env', oldText: 'API_KEY=abc12345xyz', newText: 'API_KEY=zzz99999yyy'),
        ),
      );
      expect((timeline.entries[0] as UserEntry).text, '用 sk-ant-api03-abcdefghijklmnopqrstuvwxyz012345 登录');
      expect(byId(timeline, 'a1')?.text, '好的，key 是 sk-****');
      expect(byId(timeline, 't1')?.title, 'curl -H "Authorization: Bearer ****"');
      expect(byId(timeline, 't1')?.input, '{"token":"****"}');
      expect(byId(timeline, 't1')?.output, 'ok sk-****');
      expect(byId(timeline, 't1')?.diff?.oldText, 'API_KEY=****');
      expect(byId(timeline, 't1')?.diff?.newText, 'API_KEY=****');
    });

    test('线格式同样清洗；output 另剥 ANSI 转义', () {
      final timeline = Timeline();
      timeline.apply({'type': 'item-start', 'itemId': 't1', 'kind': 'tool', 'output': '\u001B[32mok\u001B[0m'});
      expect(byId(timeline, 't1')?.output, 'ok');
      timeline.apply({'type': 'item-delta', 'itemId': 't1', 'field': 'output', 'delta': '\u001B[31mred\u001B[0m'});
      expect(byId(timeline, 't1')?.text, 'red');
      timeline.apply({'type': 'item-update', 'itemId': 't1', 'patch': {'output': '\u001B[1mbold\u001B[0m'}});
      expect(byId(timeline, 't1')?.output, 'bold');
    });
  });
}
