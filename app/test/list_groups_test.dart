import 'package:fleet/client/dto.dart';
import 'package:fleet/ui/agents/list_groups.dart';
import 'package:flutter_test/flutter_test.dart';

ConversationRecord conversation(String id, DateTime localUpdated, {bool pinned = false, String title = ''}) {
  return ConversationRecord(
    id: id,
    workspaceId: 'w1',
    agentId: 'claude-code',
    kind: 'claude-code',
    title: title,
    createdAt: localUpdated.toUtc().toIso8601String(),
    updatedAt: localUpdated.toUtc().toIso8601String(),
    status: 'idle',
    pinned: pinned ? true : null,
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

  group('isEmptyDraft', () {
    test('无标题、空闲、未置顶才是空草稿', () {
      expect(isEmptyDraft(conversation('a', now)), isTrue);
      expect(isEmptyDraft(conversation('b', now, title: '修 bug')), isFalse);
      expect(isEmptyDraft(conversation('c', now, pinned: true)), isFalse);
      final running = ConversationRecord(
        id: 'd',
        workspaceId: 'w1',
        agentId: 'claude-code',
        kind: 'claude-code',
        title: '',
        createdAt: now.toUtc().toIso8601String(),
        updatedAt: now.toUtc().toIso8601String(),
        status: 'running',
      );
      expect(isEmptyDraft(running), isFalse);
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
  });
}
