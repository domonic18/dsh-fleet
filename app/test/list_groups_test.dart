import 'package:fleet/client/dto.dart';
import 'package:fleet/ui/agents/list_groups.dart';
import 'package:flutter_test/flutter_test.dart';

ConversationRecord conversation(
  String id,
  DateTime localUpdated, {
  bool pinned = false,
  String title = '',
  String status = 'idle',
  String? lastSeenAt,
}) {
  return ConversationRecord(
    id: id,
    workspaceId: 'w1',
    agentId: 'claude-code',
    kind: 'claude-code',
    title: title,
    createdAt: localUpdated.toUtc().toIso8601String(),
    updatedAt: localUpdated.toUtc().toIso8601String(),
    status: status,
    pinned: pinned ? true : null,
    lastSeenAt: lastSeenAt,
  );
}

// 固定在周三的本地正午，避免跨周边界随机性
final now = DateTime(2026, 12, 23, 12);

void main() {
  group('daySection', () {
    test('本地日历日分组，周一起算', () {
      expect(daySection(DateTime(2026, 12, 23, 0, 5), now), DaySection.today);
      expect(daySection(DateTime(2026, 12, 23, 23, 59), now), DaySection.today);
      expect(daySection(DateTime(2026, 12, 22, 23, 59), now), DaySection.yesterday);
      expect(daySection(DateTime(2026, 12, 21, 10), now), DaySection.thisWeek); // 周一
      expect(daySection(DateTime(2026, 12, 20, 10), now), DaySection.earlier); // 上周日
      expect(daySection(DateTime(2026, 12, 24, 10), now), DaySection.today); // 未来时间归今天
    });

    test('UTC 时间戳按本地日历日判组', () {
      // 本地 2026-12-23 07:00 对应的 UTC 时刻，daySection 需按本地日判为今天
      final localMorning = DateTime(2026, 12, 23, 7);
      expect(daySection(localMorning.toUtc().toLocal(), now), DaySection.today);
    });
  });

  group('formatUpdatedLabel', () {
    test('今天/昨天带前缀，更早给月-日与时刻；非法时间回空串', () {
      expect(formatUpdatedLabel(DateTime(2026, 12, 23, 8, 28).toUtc().toIso8601String(), now: now), '今天 08:28');
      expect(formatUpdatedLabel(DateTime(2026, 12, 22, 22, 23).toUtc().toIso8601String(), now: now), '昨天 22:23');
      expect(formatUpdatedLabel(DateTime(2026, 12, 1, 9, 5).toUtc().toIso8601String(), now: now), '12-01 09:05');
      expect(formatUpdatedLabel('not-a-date', now: now), '');
    });
  });

  group('formatMessageTime', () {
    test('今天/昨天带前缀，更早给月-日，跨年带年份', () {
      expect(formatMessageTime(DateTime(2026, 12, 23, 8, 5), now: now), '今天 08:05');
      expect(formatMessageTime(DateTime(2026, 12, 22, 22, 23), now: now), '昨天 22:23');
      expect(formatMessageTime(DateTime(2026, 12, 1, 9, 5), now: now), '12-01 09:05');
      expect(formatMessageTime(DateTime(2025, 12, 23, 9, 5), now: now), '2025-12-23 09:05');
    });
  });

  group('isEmptyDraft', () {
    test('无标题、空闲、未置顶才是空草稿', () {
      expect(isEmptyDraft(conversation('a', now)), isTrue);
      expect(isEmptyDraft(conversation('b', now, title: '修 bug')), isFalse);
      expect(isEmptyDraft(conversation('c', now, pinned: true)), isFalse);
      expect(isEmptyDraft(conversation('d', now, status: 'running')), isFalse);
    });
  });

  group('unread', () {
    final updated = DateTime(2026, 12, 23, 12).toUtc().toIso8601String();

    test('seen 落后于 updatedAt 且空闲才算未读；从未看过、运行中都不算', () {
      expect(conversation('never', now).unread, isFalse);
      expect(conversation('stale', now, lastSeenAt: DateTime(2026, 12, 23, 11).toUtc().toIso8601String()).unread, isTrue);
      expect(conversation('fresh', now, lastSeenAt: updated).unread, isFalse);
      expect(conversation('ahead', now, lastSeenAt: DateTime(2026, 12, 23, 13).toUtc().toIso8601String()).unread, isFalse);
      expect(conversation('live', now, status: 'running', lastSeenAt: DateTime(2026, 12, 23, 11).toUtc().toIso8601String()).unread, isFalse);
    });

    test('fromJson 读 lastSeenAt，缺省为 null', () {
      final parsed = ConversationRecord.fromJson({
        'id': 'x',
        'workspaceId': 'w1',
        'agentId': 'claude-code',
        'kind': 'claude-code',
        'title': '',
        'createdAt': updated,
        'updatedAt': updated,
        'status': 'idle',
        'lastSeenAt': updated,
      });
      expect(parsed.lastSeenAt, updated);
      expect(parsed.unread, isFalse);
      final missing = ConversationRecord.fromJson({
        'id': 'y',
        'workspaceId': 'w1',
        'agentId': 'claude-code',
        'kind': 'claude-code',
        'title': '',
        'createdAt': updated,
        'updatedAt': updated,
        'status': 'idle',
      });
      expect(missing.lastSeenAt, isNull);
    });
  });

  group('matchesConversationFilter', () {
    test('全部放行；运行中看 status；待确认看 pendingRequests', () {
      const requests = {'c': 2};
      expect(matchesConversationFilter(conversation('a', now), ConversationFilter.all, requests), isTrue);
      expect(matchesConversationFilter(conversation('b', now, status: 'running'), ConversationFilter.running, requests), isTrue);
      expect(matchesConversationFilter(conversation('a', now), ConversationFilter.running, requests), isFalse);
      expect(matchesConversationFilter(conversation('c', now), ConversationFilter.pending, requests), isTrue);
      expect(matchesConversationFilter(conversation('a', now), ConversationFilter.pending, requests), isFalse);
      expect(matchesConversationFilter(conversation('c', now), ConversationFilter.pending, const {}), isFalse);
    });
  });

  group('sessionTitle', () {
    test('有名字用名字，否则回落短 sessionId（去前缀取 12 字符）', () {
      expect(shortSessionId('session-abc123456789xyz'), 'abc123456789');
      expect(shortSessionId('s-1'), 's-1');
      expect(sessionTitle(const SessionSummary(sessionId: 'session-abc123456789xyz')), 'abc123456789');
      expect(sessionTitle(const SessionSummary(sessionId: 's-1', title: '引擎会话')), '引擎会话');
      expect(sessionTitle(const SessionSummary(sessionId: 's-1', title: '')), 's-1');
    });

    test('原生会话置顶在前，其余保持宿主顺序', () {
      final ordered = sessionsPinnedFirst(const [
        SessionSummary(sessionId: 'a'),
        SessionSummary(sessionId: 'b', pinned: true),
        SessionSummary(sessionId: 'c'),
        SessionSummary(sessionId: 'd', pinned: true),
      ]);
      expect(ordered.map((session) => session.sessionId), ['b', 'd', 'a', 'c']);
    });
  });

  group('abbreviateDir', () {
    test('home 下路径用 ~ 缩写，其它原样；尾部斜杠归一', () {
      expect(abbreviateDir('/Users/me', '/Users/me'), '~');
      expect(abbreviateDir('/Users/me/proj', '/Users/me'), '~/proj');
      expect(abbreviateDir('/Users/me/proj/', '/Users/me/'), '~/proj');
      expect(abbreviateDir('/srv/app', '/Users/me'), '/srv/app');
      expect(abbreviateDir('/Users/me2/proj', '/Users/me'), '/Users/me2/proj');
      expect(abbreviateDir('/srv/app', ''), '/srv/app');
    });
  });

  group('buildSections', () {
    test('置顶块最前，其余按日组且组内 updatedAt 倒序', () {
      final sections = buildSections([
        conversation('old', DateTime(2026, 12, 1)),
        conversation('pin-old', DateTime(2026, 11, 1), pinned: true),
        conversation('today-1', DateTime(2026, 12, 23, 9)),
        conversation('yesterday', DateTime(2026, 12, 22, 9)),
        conversation('today-2', DateTime(2026, 12, 23, 10)),
      ], now: now);
      expect(sections.map((s) => s.label).toList(), ['置顶', '今天', '昨天', '更早']);
      expect(sections[0].conversations.map((c) => c.id), ['pin-old']);
      expect(sections[1].conversations.map((c) => c.id), ['today-2', 'today-1']);
      expect(sections[2].conversations.map((c) => c.id), ['yesterday']);
      expect(sections[3].conversations.map((c) => c.id), ['old']);
    });

    test('搜索按标题过滤（大小写不敏感）且命中「新对话」占位', () {
      final all = [
        conversation('a', DateTime(2026, 12, 23), title: 'Fix Login'),
        conversation('b', DateTime(2026, 12, 22)),
        conversation('c', DateTime(2026, 12, 22), title: '其他'),
      ];
      expect(
        buildSections(all, query: 'fix login', now: now).expand((s) => s.conversations).map((c) => c.id),
        ['a'],
      );
      expect(
        buildSections(all, query: '新对话', now: now).expand((s) => s.conversations).map((c) => c.id),
        ['b'],
      );
      expect(buildSections(all, query: '  ', now: now).expand((s) => s.conversations).length, 3);
      expect(buildSections(all, query: '不存在', now: now), isEmpty);
    });

    test('无置顶时不出现置顶块，无匹配日组不出现空组', () {
      final sections = buildSections([conversation('a', DateTime(2026, 12, 23))], now: now);
      expect(sections.map((s) => s.label).toList(), ['今天']);
    });

    test('状态过滤在搜索之前：被滤掉的不参与搜索', () {
      final all = [
        conversation('a', DateTime(2026, 12, 23), title: 'Fix Login', status: 'running'),
        conversation('b', DateTime(2026, 12, 22), title: 'Fix Other'),
      ];
      expect(
        buildSections(all, query: 'fix', filter: ConversationFilter.running, now: now).expand((s) => s.conversations).map((c) => c.id),
        ['a'],
      );
      expect(
        buildSections(all, query: 'fix', filter: ConversationFilter.pending, pendingRequests: const {'b': 1}, now: now)
            .expand((s) => s.conversations)
            .map((c) => c.id),
        ['b'],
      );
      expect(buildSections(all, filter: ConversationFilter.pending, now: now), isEmpty);
    });
  });
}
