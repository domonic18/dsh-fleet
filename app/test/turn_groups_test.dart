import 'package:flutter_test/flutter_test.dart';

import 'package:fleet/state/timeline.dart';
import 'package:fleet/state/turn_groups.dart';
import 'package:fleet/state/usage_labels.dart';

// 用真实投影构建 entries，顺带锁定 Timeline 与 groupTurns 的衔接
List<TimelineEntry> _entries(List<Map<String, dynamic>> events) => projectEvents(events).entries;

// 不做 finalize 的在线时间线：保留 pending 审批/提问，模拟运行中会话
List<TimelineEntry> _live(List<Map<String, dynamic>> events) {
  final timeline = Timeline();
  for (final event in events) {
    timeline.apply(event);
  }
  return timeline.entries;
}

Map<String, dynamic> _start(String id, String kind, {String? status, String? toolName}) => {
  'type': 'item-start',
  'itemId': id,
  'kind': kind,
  'status': ?status,
  'toolName': ?toolName,
};

Map<String, dynamic> _final(String id, {String status = 'done'}) => {
  'type': 'item-final',
  'itemId': id,
  'patch': {'status': status},
};

List<String> _kinds(List<TimelineEntry> entries) => [
  for (final entry in entries)
    if (entry is UserEntry) 'user' else (entry as ItemEntry).item.kind.name,
];

void main() {
  group('groupTurns', () {
    test('已结束回合：过程条目进 process，assistant/error/notice 留 visible，计数正确', () {
      final groups = groupTurns(
        _entries([
          {'type': 'user-message', 'text': '修一下'},
          {'type': 'turn-start'},
          _start('r1', 'reasoning'),
          _final('r1'),
          _start('t1', 'tool', toolName: 'Bash'),
          _final('t1'),
          _start('p1', 'approval', status: 'pending'),
          _final('p1', status: 'resolved'),
          _start('a1', 'assistant'),
          _final('a1'),
          _start('t2', 'tool', toolName: 'Edit'),
          _final('t2'),
          _start('a2', 'assistant'),
          _final('a2'),
          {'type': 'turn-end', 'status': 'ok'},
        ]),
        conversationRunning: false,
      );
      expect(groups, hasLength(1));
      final turn = groups.single;
      expect(turn.user?.text, '修一下');
      expect(turn.finished, isTrue);
      expect(_kinds(turn.visible), ['assistant', 'assistant']);
      expect(_kinds(turn.process), ['reasoning', 'tool', 'approval', 'tool']);
      expect(turn.toolCount, 2);
      expect(turn.messageCount, 2);
      expect(turn.approvalCount, 1);
      expect(turn.status, TurnStatus.ok);
    });

    test('最后回合运行中：全部留在 visible，待审批不折叠', () {
      final groups = groupTurns(
        _live([
          {'type': 'user-message', 'text': '跑起来'},
          {'type': 'turn-start'},
          _start('t1', 'tool', toolName: 'Bash'),
          _final('t1'),
          _start('p1', 'approval', status: 'pending'),
        ]),
        conversationRunning: true,
      );
      final turn = groups.single;
      expect(turn.finished, isFalse);
      expect(turn.process, isEmpty);
      expect(_kinds(turn.visible), ['tool', 'approval']);
    });

    test('对话已停但最后回合仍挂着待处理审批：不折叠', () {
      final groups = groupTurns(
        _live([
          {'type': 'user-message', 'text': '跑起来'},
          _start('t1', 'tool', toolName: 'Bash'),
          _final('t1'),
          _start('q1', 'question', status: 'pending'),
        ]),
        conversationRunning: false,
      );
      expect(groups.single.finished, isFalse);
      expect(groups.single.process, isEmpty);
    });

    test('多回合：非最后回合即使状态未收尾也折叠；首条用户消息前的孤立条目成隐式回合', () {
      final groups = groupTurns(
        _entries([
          _start('n0', 'notice', status: 'done'),
          {'type': 'user-message', 'text': '第一问'},
          _start('t1', 'tool', toolName: 'Read'),
          _start('a1', 'assistant'),
          _final('a1'),
          {'type': 'user-message', 'text': '第二问'},
          _start('t2', 'tool', toolName: 'Grep'),
          _final('t2'),
        ]),
        conversationRunning: true,
      );
      expect(groups, hasLength(3));
      expect(groups[0].user, isNull);
      expect(groups[0].finished, isTrue);
      expect(_kinds(groups[0].visible), ['notice']);
      expect(groups[1].user?.text, '第一问');
      expect(groups[1].finished, isTrue);
      expect(_kinds(groups[1].visible), ['assistant']);
      expect(_kinds(groups[1].process), ['tool']);
      expect(groups[2].finished, isFalse);
      expect(_kinds(groups[2].visible), ['tool']);
    });

    test('status：error 条目优先，其次过程条目 interrupted，仅审批取消算 ok', () {
      TurnGroup single(List<Map<String, dynamic>> events, {bool running = false}) =>
          groupTurns(_entries(events), conversationRunning: running).single;

      expect(
        single([
          {'type': 'user-message', 'text': 'x'},
          _start('e1', 'error', status: 'failed'),
          _final('e1'),
        ]).status,
        TurnStatus.error,
      );
      expect(
        single([
          {'type': 'user-message', 'text': 'x'},
          _start('t1', 'tool', toolName: 'Bash'),
          _final('t1', status: 'failed'),
        ]).status,
        TurnStatus.error,
      );
      expect(
        single([
          {'type': 'user-message', 'text': 'x'},
          _start('a1', 'assistant'),
          _start('t1', 'tool', toolName: 'Bash'),
        ]).status,
        TurnStatus.interrupted,
      );
      expect(
        single([
          {'type': 'user-message', 'text': 'x'},
          _start('p1', 'approval', status: 'pending'),
          _final('p1', status: 'cancelled'),
        ]).status,
        TurnStatus.ok,
      );
    });

    test('turn-end 收尾回合并携带 usage；cancelled 收尾落 cancelled', () {
      final groups = groupTurns(
        _entries([
          {'type': 'user-message', 'text': '第一问'},
          _start('t1', 'tool', toolName: 'Bash'),
          _final('t1'),
          _start('a1', 'assistant'),
          _final('a1'),
          {
            'type': 'turn-end',
            'status': 'ok',
            'usage': {'durationMs': 12000, 'inputTokens': 100, 'outputTokens': 20},
          },
          {'type': 'user-message', 'text': '第二问'},
          _start('a2', 'assistant'),
          _final('a2'),
          {'type': 'turn-end', 'status': 'cancelled'},
        ]),
        conversationRunning: false,
      );
      expect(groups, hasLength(2));
      expect(groups[0].end?.status, TurnStatus.ok);
      expect(groups[0].usage?.formatSummary(groups[0].toolCount), '12 秒 · 1 步 · 120 tokens');
      expect(groups[0].status, TurnStatus.ok);
      expect(groups[1].end?.status, TurnStatus.cancelled);
      expect(groups[1].usage, isNull);
      expect(groups[1].status, TurnStatus.cancelled);
      expect(groups[1].finished, isTrue);
    });

    test('回合带出最后一次 TodoWrite 清单；新回合没有则为 null', () {
      Map<String, dynamic> todo(String id, String content) => {
        'type': 'item-start',
        'itemId': id,
        'kind': 'tool',
        'toolName': 'TodoWrite',
        'input': '{"todos":[{"content":"$content","status":"in_progress"}]}',
      };
      final groups = groupTurns(
        _entries([
          {'type': 'user-message', 'text': '第一问'},
          todo('td1', '旧清单'),
          _final('td1'),
          todo('td2', '新清单'),
          _final('td2'),
          {'type': 'turn-end', 'status': 'ok'},
          {'type': 'user-message', 'text': '第二问'},
          _start('a2', 'assistant'),
          _final('a2'),
          {'type': 'turn-end', 'status': 'ok'},
        ]),
        conversationRunning: false,
      );
      expect(groups, hasLength(2));
      expect(groups[0].todos?.map((item) => item.content), ['新清单']);
      expect(groups[1].todos, isNull);
    });

    test('空时间线返回空', () {
      expect(groupTurns(const [], conversationRunning: false), isEmpty);
    });
  });

  group('retryableGroup', () {
    TurnGroup? retryable(List<Map<String, dynamic>> events, {bool running = false, bool live = false}) =>
        retryableGroup(
          groupTurns(live ? _live(events) : _entries(events), conversationRunning: running),
          conversationRunning: running,
        );

    test('最后一回合失败/取消/被中断且会话已停 → 可重试并带用户消息', () {
      expect(
        retryable([
          {'type': 'user-message', 'text': 'x'},
          _start('e1', 'error', status: 'failed'),
          _final('e1'),
        ])?.user?.text,
        'x',
      );
      expect(
        retryable([
          {'type': 'user-message', 'text': 'x'},
          {'type': 'turn-end', 'status': 'error'},
        ]),
        isNotNull,
      );
      expect(
        retryable([
          {'type': 'user-message', 'text': 'x'},
          {'type': 'turn-end', 'status': 'cancelled'},
        ]),
        isNotNull,
      );
      expect(
        retryable([
          {'type': 'user-message', 'text': 'x'},
          _start('t1', 'tool', toolName: 'Bash'),
        ]),
        isNotNull,
      );
    });

    test('正常完成、运行中、没有用户消息（孤立条目回合）→ 不可重试；前面回合失败不算', () {
      expect(
        retryable([
          {'type': 'user-message', 'text': 'x'},
          {'type': 'turn-end', 'status': 'ok'},
        ]),
        isNull,
      );
      expect(
        retryable([
          {'type': 'user-message', 'text': 'x'},
          _start('t1', 'tool', toolName: 'Bash'),
          _final('t1'),
        ]),
        isNull,
      );
      expect(
        retryable([
          {'type': 'user-message', 'text': 'x'},
          {'type': 'turn-end', 'status': 'error'},
        ], running: true),
        isNull,
      );
      expect(retryable([_start('e1', 'error', status: 'failed')]), isNull);
      expect(
        retryable([
          {'type': 'user-message', 'text': '一'},
          {'type': 'turn-end', 'status': 'error'},
          {'type': 'user-message', 'text': '二'},
          {'type': 'turn-end', 'status': 'ok'},
        ]),
        isNull,
      );
      expect(
        retryable([
          {'type': 'user-message', 'text': 'x'},
          _start('t1', 'tool', toolName: 'Bash'),
        ], live: true),
        isNull,
      );
    });
  });
}
