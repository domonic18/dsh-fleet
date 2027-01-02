import 'package:fleet/client/dto.dart';
import 'package:fleet/ui/agents/list/bot_overview.dart';
import 'package:fleet/ui/agents/list_groups.dart';
import 'package:flutter_test/flutter_test.dart';

String _iso(DateTime local) => local.toUtc().toIso8601String();

final _now = DateTime(2026, 12, 29, 12);

WorkspaceRecord _bot(String id, String name, {String? path, bool? pinned, String? addedAt}) => WorkspaceRecord(
  id: id,
  path: path ?? '/Users/me/$name',
  name: name,
  addedAt: addedAt ?? _iso(DateTime(2026, 12, 1)),
  pinned: pinned,
);

ConversationRecord _conv(
  String id,
  String workspaceId, {
  String title = '对话',
  String? preview,
  required DateTime updatedAt,
  ConversationStatus status = ConversationStatus.idle,
  String? lastSeenAt,
}) => ConversationRecord(
  id: id,
  workspaceId: workspaceId,
  agentId: 'claude-code',
  kind: 'claude-code',
  title: title,
  createdAt: _iso(DateTime(2026, 12, 1)),
  updatedAt: _iso(updatedAt),
  status: status,
  preview: preview,
  lastSeenAt: lastSeenAt,
);

void main() {
  test('formatListTime：今天 HH:mm、昨天、更早 MM-DD、非法空串', () {
    expect(formatListTime(_iso(DateTime(2026, 12, 29, 8, 5)), now: _now), '08:05');
    expect(formatListTime(_iso(DateTime(2026, 12, 28, 23, 0)), now: _now), '昨天');
    expect(formatListTime(_iso(DateTime(2026, 12, 20, 9, 0)), now: _now), '12-20');
    expect(formatListTime('bad', now: _now), '');
  });

  test('聚合每个机器人：最近对话预览、时间、运行/待确认/未读数，排除空草稿', () {
    final bots = [_bot('w1', 'alpha', pinned: true)];
    final convs = [
      _conv('c1', 'w1', preview: '旧消息', updatedAt: DateTime(2026, 12, 28, 9), lastSeenAt: _iso(DateTime(2026, 12, 29))),
      _conv(
        'c2',
        'w1',
        preview: '最新回答',
        updatedAt: DateTime(2026, 12, 29, 10, 32),
        lastSeenAt: _iso(DateTime(2026, 12, 28)),
      ),
      _conv('c3', 'w1', status: ConversationStatus.running, updatedAt: DateTime(2026, 12, 27, 9)),
      // 空草稿（无标题、idle、未置顶）不计入
      _conv('draft', 'w1', title: '', updatedAt: DateTime(2026, 12, 29, 11, 59)),
    ];
    final summaries = buildBotSummaries(bots, convs, pendingRequests: const {'c3': 1}, now: _now);
    final summary = summaries.single;
    expect(summary.latest?.id, 'c2');
    expect(summary.preview, '最新回答');
    expect(summary.timeLabel, '10:32');
    expect(summary.running, isTrue);
    expect(summary.pending, isTrue);
    // c2 lastSeenAt 落后 updatedAt → 未读；c1 已读；running 不算未读
    expect(summary.unreadCount, 1);
    expect(summary.sessionCount, 3);
  });

  test('预览回落：无 preview 用标题，无对话用 DSH 会话标题（cwd 去尾斜杠匹配）', () {
    final bots = [_bot('w1', 'alpha', path: '/Users/me/alpha'), _bot('w2', 'beta', path: '/Users/me/beta/')];
    final summaries = buildBotSummaries(
      bots,
      [_conv('c1', 'w1', title: '修 bug', updatedAt: DateTime(2026, 12, 29, 9))],
      dshSessions: const [SessionSummary(sessionId: 'session-abc', cwd: '/Users/me/beta', title: '引擎会话')],
      now: _now,
    );
    final alpha = summaries.where((item) => item.workspace.id == 'w1').single;
    final beta = summaries.where((item) => item.workspace.id == 'w2').single;
    expect(alpha.preview, '修 bug');
    expect(alpha.timeLabel, '09:00');
    expect(beta.preview, '引擎会话');
    expect(beta.latest, isNull);
    expect(beta.timeLabel, '');
    expect(beta.entries.whereType<DshEntry>(), hasLength(1));
  });

  test('机器人路径经符号链接登记：DSH 会话按服务端给的真实路径归入', () {
    final summary = buildBotSummary(
      const WorkspaceRecord(
        id: 'w9',
        path: '/tmp/scratch',
        name: 'scratch',
        addedAt: '',
        realPath: '/private/tmp/scratch',
      ),
      [],
      dshSessions: const [SessionSummary(sessionId: 's-real', cwd: '/private/tmp/scratch', title: '真实路径会话')],
      now: _now,
    );
    expect(summary.entries.whereType<DshEntry>().single.session.sessionId, 's-real');
    expect(summary.preview, '真实路径会话');
  });

  test('过滤「运行中」「待确认」与搜索（名称/路径/预览），过滤先于搜索', () {
    final bots = [
      _bot('w1', 'alpha', path: '/Users/me/alpha'),
      _bot('w2', 'beta', path: '/Users/me/beta'),
      _bot('w3', 'gamma', path: '/Users/me/gamma'),
    ];
    final convs = [
      _conv('c1', 'w1', preview: '部署完成', updatedAt: DateTime(2026, 12, 29, 9), status: ConversationStatus.running),
      _conv('c2', 'w2', preview: '修个 bug', updatedAt: DateTime(2026, 12, 29, 10)),
      _conv('c3', 'w3', preview: '等待审批', updatedAt: DateTime(2026, 12, 29, 8)),
    ];
    final pending = const {'c3': 1};
    List<String> names(ConversationFilter filter, {String query = ''}) => buildBotSummaries(
      bots,
      convs,
      pendingRequests: pending,
      filter: filter,
      query: query,
      now: _now,
    ).map((item) => item.workspace.name).toList();

    expect(names(ConversationFilter.running), ['alpha']);
    expect(names(ConversationFilter.pending), ['gamma']);
    expect(names(ConversationFilter.all, query: 'bug'), ['beta']);
    expect(names(ConversationFilter.all, query: 'gamma'), ['gamma']);
    expect(names(ConversationFilter.all, query: '/Users/me/beta'), ['beta']);
    expect(names(ConversationFilter.running, query: 'gamma'), isEmpty);
    expect(names(ConversationFilter.all, query: '不存在'), isEmpty);
  });

  test('搜索命中任一对话标题 / DSH 会话标题或 cwd（不只看最近预览；Agent 名不参与）', () {
    final bots = [_bot('w1', 'alpha'), _bot('w2', 'beta')];
    final convs = [
      _conv('c1', 'w1', title: '修一个 bug', preview: '已经修好了', updatedAt: DateTime(2026, 12, 29, 9)),
      _conv('c2', 'w1', title: '旧任务', preview: '已经修好了', updatedAt: DateTime(2026, 12, 28, 9)),
    ];
    const sessions = [SessionSummary(sessionId: 's1', cwd: '/Users/me/beta', title: '引擎会话')];
    List<String> names(String query) => buildBotSummaries(
      bots,
      convs,
      dshSessions: sessions,
      query: query,
      now: _now,
    ).map((item) => item.workspace.name).toList();
    expect(names('旧任务'), ['alpha']);
    expect(names('引擎'), ['beta']);
    expect(names('claude-code'), isEmpty);
  });

  test('排序：置顶在前，其余按最近消息时间倒序，无对话按 addedAt', () {
    final bots = [
      _bot('w1', 'alpha', pinned: true, addedAt: _iso(DateTime(2026, 12, 1))),
      _bot('w2', 'beta', pinned: true, addedAt: _iso(DateTime(2026, 12, 2))),
      _bot('w3', 'gamma', addedAt: _iso(DateTime(2026, 12, 3))),
      _bot('w4', 'delta', addedAt: _iso(DateTime(2026, 12, 10))),
    ];
    final convs = [
      _conv('c1', 'w1', updatedAt: DateTime(2026, 12, 20)),
      _conv('c2', 'w2', updatedAt: DateTime(2026, 12, 25)),
      _conv('c3', 'w3', updatedAt: DateTime(2026, 12, 28)),
    ];
    final names = buildBotSummaries(bots, convs, now: _now).map((item) => item.workspace.name).toList();
    expect(names, ['beta', 'alpha', 'gamma', 'delta']);
  });
}
