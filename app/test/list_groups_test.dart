import 'package:fleet/client/dto.dart';
import 'package:fleet/ui/agents/list_groups.dart';
import 'package:flutter_test/flutter_test.dart';

ConversationRecord conversation(
  String id,
  DateTime localUpdated, {
  bool pinned = false,
  String title = '',
  ConversationStatus status = ConversationStatus.idle,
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
      expect(isEmptyDraft(conversation('d', now, status: ConversationStatus.running)), isFalse);
    });
  });

  group('unread', () {
    final updated = DateTime(2026, 12, 23, 12).toUtc().toIso8601String();

    test('seen 落后于 updatedAt 且空闲才算未读；从未看过、运行中都不算', () {
      expect(conversation('never', now).unread, isFalse);
      expect(
        conversation('stale', now, lastSeenAt: DateTime(2026, 12, 23, 11).toUtc().toIso8601String()).unread,
        isTrue,
      );
      expect(conversation('fresh', now, lastSeenAt: updated).unread, isFalse);
      expect(
        conversation('ahead', now, lastSeenAt: DateTime(2026, 12, 23, 13).toUtc().toIso8601String()).unread,
        isFalse,
      );
      expect(
        conversation(
          'live',
          now,
          status: ConversationStatus.running,
          lastSeenAt: DateTime(2026, 12, 23, 11).toUtc().toIso8601String(),
        ).unread,
        isFalse,
      );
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
      expect(
        matchesConversationFilter(
          conversation('b', now, status: ConversationStatus.running),
          ConversationFilter.running,
          requests,
        ),
        isTrue,
      );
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
  });

  group('captionLocation', () {
    test('DSH 底注按真实路径认领经符号链接登记的机器人，认领不到缩写路径；外部对话按所属机器人取名', () {
      const linked = WorkspaceRecord(
        id: 'w1',
        path: '/tmp/scratch',
        name: 'scratch',
        addedAt: '',
        realPath: '/private/tmp/scratch',
      );
      const state = AgentsState(workspaces: [linked], conversations: [], catalog: [], home: '/Users/me');
      expect(captionLocation(state, workingDirectory: '/private/tmp/scratch'), 'scratch');
      expect(captionLocation(state, workingDirectory: '/tmp/scratch/'), 'scratch');
      expect(captionLocation(state, workingDirectory: '/Users/me/other'), '~/other');
      expect(captionLocation(state, workingDirectory: null), '引擎默认目录');
      expect(captionLocation(state, workspaceId: 'w1'), 'scratch');
      // 机器人已移除 / 快照还没到：外部对话回落「工作区」
      expect(captionLocation(state, workspaceId: 'gone'), '工作区');
      expect(captionLocation(null, workspaceId: 'w1'), '工作区');
    });
  });

  group('formatIsoTime', () {
    test('ISO 串转本地 YYYY-MM-DD HH:mm:ss，解析不了原样显示', () {
      final local = DateTime(2026, 12, 30, 17, 50, 3);
      expect(formatIsoTime(local.toUtc().toIso8601String()), '2026-12-30 17:50:03');
      expect(formatIsoTime('2026-12-30T17:50:00'), '2026-12-30 17:50:00');
      expect(formatIsoTime('bad'), 'bad');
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
}
