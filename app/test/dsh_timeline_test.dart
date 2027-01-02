import 'package:fleet/state/detail_data.dart';
import 'package:fleet/state/dsh_timeline.dart';
import 'package:fleet/state/timeline.dart';
import 'package:fleet/state/turn_groups.dart';
import 'package:flutter_test/flutter_test.dart';

import 'dsh_timeline_fixture.dart';

void main() {
  final snapshot = <String, dynamic>{
    'header': {'cwd': '/repo', 'createdAt': 1000},
    'projections': {
      'values': {
        'title': '测试会话',
        'modelSelection': {
          'next': {'provider': 'p', 'model': 'm', 'reasoningEffort': 'high'},
        },
        'permissions': {'currentValue': 'default'},
        'inbox': {
          'next-turn': [
            {
              'id': 'q1',
              'content': [
                {'type': 'text', 'text': '排队1'},
              ],
            },
          ],
          'next-step': <dynamic>[],
        },
      },
    },
    'records': [
      dshEvent(
        'user/message',
        seq: 1,
        time: 1100,
        data: {
          'content': [
            {'type': 'text', 'text': '你好'},
          ],
          'source': {'kind': 'user'},
        },
      ),
      dshEvent(
        'user/message',
        seq: 2,
        time: 1101,
        data: {
          'content': [
            {'type': 'text', 'text': '系统上下文'},
          ],
          'source': {'kind': 'runtime-context'},
        },
      ),
      dshEvent('turn/start', seq: 3, time: 2000, data: {'turn': 1}),
      dshEvent(
        'assistant/message',
        seq: 4,
        time: 2100,
        data: {
          'turn': 1,
          'step': 1,
          'message': {
            'role': 'assistant',
            'content': [
              {'type': 'reasoning', 'text': '想一下'},
              {'type': 'text', 'text': '好的'},
              {'type': 'tool-call', 'id': 'c1', 'name': 'edit', 'arguments': '{"file_path":"a.ts"}'},
            ],
          },
          'usage': {'inputTokens': 100, 'outputTokens': 20, 'cacheReadTokens': 30, 'cacheWriteTokens': 5},
        },
      ),
      dshEvent(
        'tool/call',
        seq: 5,
        time: 2200,
        data: {
          'turn': 1,
          'step': 1,
          'callId': 'c1',
          'name': 'edit',
          'arguments': '{"file_path":"a.ts","old_string":"a","new_string":"b"}',
        },
      ),
      dshEvent(
        'tool/result',
        seq: 6,
        time: 2300,
        data: {
          'turn': 1,
          'step': 1,
          'message': {
            'role': 'tool',
            'toolCallId': 'c1',
            'content': [
              {'type': 'text', 'text': '已修改'},
            ],
          },
          'meta': {
            'diffs': [
              {'path': 'a.ts', 'oldText': 'a', 'newText': 'b'},
            ],
          },
        },
      ),
      dshEvent(
        'assistant/message',
        seq: 7,
        time: 2400,
        data: {
          'turn': 1,
          'step': 2,
          'message': {
            'content': [
              {'type': 'text', 'text': '完成'},
            ],
          },
          'usage': {'inputTokens': 50, 'outputTokens': 10},
        },
      ),
      dshEvent(
        'turn/end',
        seq: 8,
        time: 5000,
        data: {
          'turn': 1,
          'reason': {'kind': 'completed'},
        },
      ),
    ],
  };

  test('快照回放：用户消息/助手文本/工具与 diff/回合用量', () {
    final timeline = DshTimeline.fromSnapshot(snapshot);
    final projection = timeline.projection;
    expect(projection.running, isFalse);
    expect(projection.title, '测试会话');
    expect(projection.modelRef?.provider, 'p');
    expect(projection.modelRef?.model, 'm');
    expect(projection.modelRef?.reasoningEffort, 'high');
    expect(projection.permissionPreset, 'default');
    expect(projection.workingDirectory, '/repo');
    expect(projection.createdAtMs, 1000);
    expect(projection.updatedAtMs, 5000);
    expect(projection.queue.map((item) => item.text), ['排队1']);

    final users = projection.entries.whereType<UserEntry>().toList();
    expect(users.map((entry) => entry.text), ['你好']);

    final assistants = dshItems(timeline, ItemKind.assistant);
    expect(assistants.map((item) => item.text), ['好的', '完成']);
    expect(dshItems(timeline, ItemKind.reasoning).map((item) => item.text), ['想一下']);

    final tools = dshItems(timeline, ItemKind.tool);
    expect(tools.length, 1);
    expect(tools.single.toolName, 'Edit');
    expect(tools.single.title, 'a.ts');
    expect(tools.single.status, ItemStatus.done);
    expect(tools.single.output, '已修改');
    expect(tools.single.diff?.path, 'a.ts');
    expect(tools.single.diff?.oldText, 'a');
    expect(tools.single.diff?.newText, 'b');

    final data = DetailData.from(projection.entries, conversationRunning: false);
    expect(data.turns, 1);
    expect(data.tools, 1);
    expect(data.diffs.single.path, 'a.ts');
    expect(data.totalUsage?.durationMs, 3000);
    expect(data.totalUsage?.inputTokens, 150);
    expect(data.totalUsage?.outputTokens, 30);
    expect(data.totalUsage?.cacheReadTokens, 30);
    expect(data.totalUsage?.cacheCreationTokens, 5);
    final end = projection.entries.whereType<TurnEndEntry>().single;
    expect(end.endedAt, DateTime.fromMillisecondsSinceEpoch(5000));
  });

  test('审批事件：asked/decided 收敛为只读审批卡，未决在快照收敛成 cancelled', () {
    final timeline = DshTimeline();
    timeline.applyEvent({
      'type': 'turn/start',
      'seq': 1,
      'time': 10,
      'data': {'turn': 1},
    });
    timeline.applyEvent({
      'type': 'approval/asked',
      'seq': 2,
      'time': 11,
      'data': {'id': 'a1', 'toolName': 'bash', 'reason': '执行命令'},
    });
    var approvals = dshItems(timeline, ItemKind.approval);
    expect(approvals.single.status, ItemStatus.pending);
    expect(approvals.single.title, '工具审批：bash');
    expect(approvals.single.detail, '执行命令');
    expect(approvals.single.requestId, isNull);

    timeline.applyEvent({
      'type': 'approval/decided',
      'seq': 3,
      'time': 12,
      'data': {'id': 'a1', 'outcome': 'rejected'},
    });
    approvals = dshItems(timeline, ItemKind.approval);
    expect(approvals.single.status, ItemStatus.failed);
    expect(approvals.single.decision?['label'], '已拒绝');

    final stale = DshTimeline.fromSnapshot({
      'records': [
        dshEvent('turn/start', seq: 1, time: 10, data: {'turn': 1}),
        dshEvent('approval/asked', seq: 2, time: 11, data: {'id': 'a2', 'toolName': 'bash'}),
        dshEvent(
          'turn/end',
          seq: 3,
          time: 12,
          data: {
            'turn': 1,
            'reason': {'kind': 'completed'},
          },
        ),
      ],
    });
    expect(dshItems(stale, ItemKind.approval).single.status, ItemStatus.cancelled);
  });

  test('队列拼接：inserted 插入、removedCount 移除，next-turn 排在 next-step 前', () {
    final timeline = DshTimeline();
    timeline.applyEvent({
      'type': 'agent/inbox/spliced',
      'seq': 1,
      'data': {
        'target': 'next-turn',
        'start': 0,
        'inserted': [
          {
            'id': 'm1',
            'content': [
              {'type': 'text', 'text': '第一条'},
            ],
          },
          {
            'id': 'm2',
            'content': [
              {'type': 'text', 'text': '第二条'},
            ],
          },
        ],
      },
    });
    expect(timeline.projection.queue.map((item) => item.id), ['m1', 'm2']);

    timeline.applyEvent({
      'type': 'agent/inbox/spliced',
      'seq': 2,
      'data': {'target': 'next-turn', 'start': 0, 'removedCount': 1, 'inserted': <dynamic>[]},
    });
    expect(timeline.projection.queue.map((item) => item.id), ['m2']);

    timeline.applyEvent({
      'type': 'agent/inbox/spliced',
      'seq': 3,
      'data': {
        'target': 'next-step',
        'start': 0,
        'inserted': [
          {
            'id': 's1',
            'content': [
              {'type': 'text', 'text': '插队'},
            ],
          },
        ],
      },
    });
    expect(timeline.projection.queue.map((item) => item.id), ['m2', 's1']);
  });

  test('回合异常结束：产出错误卡、状态 error 且末回合可重试', () {
    final timeline = DshTimeline();
    timeline.applyEvent({
      'type': 'user/message',
      'seq': 1,
      'time': 10,
      'data': {
        'content': [
          {'type': 'text', 'text': '再来'},
        ],
        'source': {'kind': 'user'},
      },
    });
    timeline.applyEvent({
      'type': 'turn/start',
      'seq': 2,
      'time': 11,
      'data': {'turn': 1},
    });
    timeline.applyEvent({
      'type': 'turn/end',
      'seq': 3,
      'time': 12,
      'data': {
        'turn': 1,
        'reason': {
          'kind': 'error',
          'error': {'message': '凭据缺失'},
        },
      },
    });
    final projection = timeline.projection;
    expect(projection.running, isFalse);
    final errors = dshItems(timeline, ItemKind.error);
    expect(errors.single.text, '凭据缺失');
    expect(errors.single.status, ItemStatus.failed);
    final groups = groupTurns(projection.entries, conversationRunning: false);
    expect(groups.single.status, TurnStatus.error);
    expect(retryableGroup(groups, conversationRunning: false), isNotNull);
  });
}
