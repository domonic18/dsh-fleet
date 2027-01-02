import 'package:fleet/client/dto.dart';
import 'package:fleet/client/sse.dart';
import 'package:fleet/state/app_state.dart';
import 'package:fleet/state/conversation.dart';
import 'package:fleet/state/dsh_state.dart';
import 'package:fleet/state/mcp_state.dart';
import 'package:fleet/state/timeline.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';

import 'sse_fixture.dart';

// 记录控制器对目录的回写（同步、标已读），不连 HTTP
class _RecordingApp extends AppStateController {
  int syncs = 0;
  final markedSeen = <String>[];

  @override
  Future<AgentsState> build() async => const AgentsState(workspaces: [], conversations: [], catalog: [], home: '/h');

  @override
  Future<void> sync() async => syncs++;

  @override
  Future<void> markSeen(String conversationId) async => markedSeen.add(conversationId);
}

Map<String, dynamic> _conversation({String status = 'idle', String title = '标题', String? lastSeenAt}) => {
  'id': 'c1',
  'workspaceId': 'w1',
  'agentId': 'claude-code',
  'kind': 'claude-code',
  'title': title,
  'createdAt': '2026-12-31T00:00:00.000Z',
  'updatedAt': '2026-12-31T00:10:00.000Z',
  'status': status,
  'lastSeenAt': ?lastSeenAt,
};

Map<String, dynamic> _record(Map<String, dynamic> event, {int seq = 1}) => {
  'conversationId': 'c1',
  'seq': seq,
  'at': '2026-12-31T00:10:0${seq % 10}.000Z',
  'event': event,
};

Map<String, dynamic> _dshEvent(String type, Map<String, dynamic> data) => {
  'type': type,
  'seq': 1,
  'time': 1100,
  'data': data,
};

void main() {
  late FakeSseFactory sse;
  late _RecordingApp app;

  setUp(() {
    sse = FakeSseFactory();
    app = _RecordingApp();
  });

  ProviderContainer create({required List<Override> extra}) =>
      ProviderContainer(overrides: [appStateProvider.overrideWith(() => app), sse.override, ...extra]);

  group('ConversationController 帧处理', () {
    test('按对话 id 建流，订阅方走光即停流', () async {
      final container = create(extra: const []);
      final subscription = container.listen(conversationProvider('c1'), (_, _) {});
      final connection = sse.connections.single;
      expect(connection.path, '/api/agents/events?conversationId=c1');
      expect(connection.starts, 1);
      subscription.close();
      await container.pump();
      expect(connection.stops, 1);
      container.dispose();
    });

    test('快照：重建时间线、状态在线；未读的对话顺手标已读', () async {
      final container = create(extra: const []);
      container.listen(conversationProvider('c1'), (_, _) {});
      sse.connections.single.emit({
        'kind': 'snapshot',
        'conversation': _conversation(lastSeenAt: '2026-12-31T00:00:00.000Z'),
        'events': [
          _record({'type': 'user-message', 'text': '你好'}, seq: 1),
          _record({'type': 'item-start', 'itemId': 'a1', 'kind': 'assistant'}, seq: 2),
          _record({
            'type': 'item-final',
            'itemId': 'a1',
            'patch': {'text': '你也好'},
          }, seq: 3),
        ],
      });
      final state = container.read(conversationProvider('c1'))!;
      expect(state.sseStatus, SseStatus.online);
      expect(state.fatal, isNull);
      expect(state.conversation?.id, 'c1');
      expect(state.timeline?.entries.length, 2);
      expect(state.timeline?.items['a1']?.text, '你也好');
      expect(state.timeline?.items['a1']?.finished, isTrue);
      await Future<void>.delayed(Duration.zero);
      expect(app.markedSeen, ['c1']);
      container.dispose();
    });

    test('status 帧换记录：状态翻转才同步目录，未读才标已读', () {
      final container = create(extra: const []);
      container.listen(conversationProvider('c1'), (_, _) {});
      final connection = sse.connections.single;
      connection.emit({'kind': 'snapshot', 'conversation': _conversation(), 'events': <Object>[]});
      connection.emit({'kind': 'status', 'conversation': _conversation(status: 'running')});
      connection.emit({'kind': 'status', 'conversation': _conversation(status: 'running', title: '换了标题')});
      expect(app.syncs, 1);
      expect(app.markedSeen, isEmpty);
      expect(container.read(conversationProvider('c1'))?.conversation?.title, '换了标题');
      container.dispose();
    });

    test('event 与 delta 帧作用到同一条时间线', () {
      final container = create(extra: const []);
      container.listen(conversationProvider('c1'), (_, _) {});
      final connection = sse.connections.single;
      connection.emit({'kind': 'snapshot', 'conversation': _conversation(status: 'running'), 'events': <Object>[]});
      connection.emit({
        'kind': 'event',
        'seq': 1,
        'at': '2026-12-31T00:10:01.000Z',
        'event': {'type': 'item-start', 'itemId': 'a1', 'kind': 'assistant'},
      });
      connection.emit({'kind': 'delta', 'itemId': 'a1', 'field': 'text', 'delta': '流式'});
      connection.emit({'kind': 'delta', 'itemId': 'a1', 'field': 'text', 'delta': '片段'});
      final items = container.read(conversationProvider('c1'))?.timeline?.items;
      expect(items?['a1']?.text, '流式片段');
      container.dispose();
    });

    test('提示帧显示文案；code=deleted 的提示停流', () {
      final container = create(extra: const []);
      container.listen(conversationProvider('c1'), (_, _) {});
      final connection = sse.connections.single;
      connection.emit({'kind': 'snapshot', 'conversation': _conversation(), 'events': <Object>[]});
      connection.emit({'kind': 'notice', 'text': '已取消 2 条排队消息'});
      expect(container.read(conversationProvider('c1'))?.notice, '已取消 2 条排队消息');
      expect(connection.stops, 0);
      connection.emit({'kind': 'notice', 'text': '对话已删除', 'code': 'deleted'});
      expect(container.read(conversationProvider('c1'))?.notice, '对话已删除');
      expect(connection.stops, 1);
      container.dispose();
    });

    test('连接状态进 sseStatus；握手失败进不可用态，之后的帧与状态一律忽略', () {
      final container = create(extra: const []);
      container.listen(conversationProvider('c1'), (_, _) {});
      final connection = sse.connections.single;
      expect(container.read(conversationProvider('c1')), isNull);
      connection.setStatus(SseStatus.online);
      connection.emit({'kind': 'snapshot', 'conversation': _conversation(), 'events': <Object>[]});
      connection.setStatus(SseStatus.offline);
      expect(container.read(conversationProvider('c1'))?.sseStatus, SseStatus.offline);
      connection.fail('对话不存在');
      final failed = container.read(conversationProvider('c1'))!;
      expect(failed.fatal, '对话不存在');
      expect(failed.conversation, isNull);
      connection.emit({'kind': 'snapshot', 'conversation': _conversation(), 'events': <Object>[]});
      connection.setStatus(SseStatus.online);
      connection.emit({'kind': 'notice', 'text': '迟到的提示'});
      expect(container.read(conversationProvider('c1')), same(failed));

      // 终态只能靠重建恢复：invalidate 后是新连接，它的快照照常生效
      container.invalidate(conversationProvider('c1'));
      container.listen(conversationProvider('c1'), (_, _) {});
      final rebuilt = sse.connections.last;
      expect(rebuilt, isNot(same(connection)));
      expect(connection.stops, 1);
      rebuilt.emit({'kind': 'snapshot', 'conversation': _conversation(), 'events': <Object>[]});
      final recovered = container.read(conversationProvider('c1'))!;
      expect(recovered.fatal, isNull);
      expect(recovered.sseStatus, SseStatus.online);
      container.dispose();
    });
  });

  group('DshSessionController 帧处理', () {
    const snapshot = {
      'kind': 'snapshot',
      'snapshot': {
        'header': {'cwd': '/repo'},
        'records': <Object>[],
      },
    };

    test('快照建投影；宿主事件与提示帧更新状态', () {
      final container = create(extra: const []);
      container.listen(dshSessionProvider('s1'), (_, _) {});
      final connection = sse.connections.single;
      expect(connection.path, '/api/dsh/events?sessionId=s1');
      connection.emit(snapshot);
      var state = container.read(dshSessionProvider('s1'))!;
      expect(state.sseStatus, SseStatus.online);
      expect(state.projection?.workingDirectory, '/repo');
      expect(state.projection?.running, isFalse);
      connection.emit({'kind': 'event', 'seq': 1, 'event': _dshEvent('turn/start', const {})});
      connection.emit({
        'kind': 'event',
        'seq': 2,
        'event': _dshEvent('user/message', {
          'content': [
            {'type': 'text', 'text': '你好'},
          ],
          'source': {'kind': 'user'},
        }),
      });
      state = container.read(dshSessionProvider('s1'))!;
      expect(state.projection?.running, isTrue);
      expect(state.projection?.entries.whereType<UserEntry>().single.text, '你好');
      connection.emit({'kind': 'notice', 'text': '引擎流中断'});
      expect(container.read(dshSessionProvider('s1'))?.notice, '引擎流中断');
      connection.fail('SSE 握手失败（HTTP 404）');
      expect(container.read(dshSessionProvider('s1'))?.fatal, 'SSE 握手失败（HTTP 404）');
      container.dispose();
    });
  });

  test('McpRunningController：snapshot 帧重建实时状态列表', () {
    final container = create(extra: const []);
    container.listen(mcpRunningProvider, (_, _) {});
    expect(container.read(mcpRunningProvider), isEmpty);
    sse.connections.single.emit({
      'kind': 'snapshot',
      'servers': [
        {
          'name': 'a',
          'configured': true,
          'status': {'state': 'connected', 'toolCount': 3},
        },
        {'name': 'b', 'configured': false},
      ],
    });
    final servers = container.read(mcpRunningProvider);
    expect(servers.map((server) => (server.name, server.state, server.toolCount)), [
      ('a', 'connected', 3),
      ('b', 'closed', null),
    ]);
    container.dispose();
  });
}
