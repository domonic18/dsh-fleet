import 'package:flutter_test/flutter_test.dart';

import 'package:fleet/client/dto.dart';
import 'package:fleet/state/timeline.dart';

TimelineItem? byId(Timeline timeline, String id) => timeline.items[id];

void main() {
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
        {
          'at': 'not-a-date',
          'event': {'type': 'turn-end', 'status': 'ok'},
        },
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
}
