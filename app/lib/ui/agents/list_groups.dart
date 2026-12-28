import '../../client/dto.dart';

enum DaySection { today, yesterday, thisWeek, earlier }

const daySectionLabels = {
  DaySection.today: '今天',
  DaySection.yesterday: '昨天',
  DaySection.thisWeek: '本周',
  DaySection.earlier: '更早',
};

// 用 UTC 日号做差，避开 DST 下 duration 跨天误差
int _dayNumber(DateTime date) =>
    DateTime.utc(date.year, date.month, date.day).millisecondsSinceEpoch ~/ Duration.millisecondsPerDay;

// 本地日历日判组，周一起算；未来时间（时钟漂移）归今天
DaySection daySection(DateTime localDate, DateTime now) {
  final diff = _dayNumber(now) - _dayNumber(localDate);
  if (diff <= 0) return DaySection.today;
  if (diff == 1) return DaySection.yesterday;
  final monday = _dayNumber(now) - (now.weekday - 1);
  return _dayNumber(localDate) >= monday ? DaySection.thisWeek : DaySection.earlier;
}

class ConversationSection {
  const ConversationSection({required this.label, required this.conversations});

  final String label;
  final List<ConversationRecord> conversations;
}

String conversationTitle(ConversationRecord conversation) =>
    conversation.title.isEmpty ? '新对话' : conversation.title;

// 新建后没发过消息的空草稿（镜像服务端 purgeExpired 的空对话判定）：列表只显示选中的那个，切走即删
bool isEmptyDraft(ConversationRecord conversation) =>
    conversation.title.isEmpty && conversation.status == 'idle' && conversation.pinned != true;

// 侧栏副标题用的本地时刻；非法时间串回空串
String formatClock(String iso) {
  final time = DateTime.tryParse(iso)?.toLocal();
  if (time == null) return '';
  String two(int value) => value.toString().padLeft(2, '0');
  return '${two(time.hour)}:${two(time.minute)}';
}

// 侧栏副标题用的更新时间标签：「今天 HH:mm」「昨天 HH:mm」「MM-DD HH:mm」；非法时间串回空串
String formatUpdatedLabel(String iso, {DateTime? now}) {
  final time = DateTime.tryParse(iso)?.toLocal();
  if (time == null) return '';
  final clock = formatClock(iso);
  final label = switch (daySection(time, now ?? DateTime.now())) {
    DaySection.today => '今天',
    DaySection.yesterday => '昨天',
    _ => '${time.month.toString().padLeft(2, '0')}-${time.day.toString().padLeft(2, '0')}',
  };
  return '$label $clock';
}

// 列表里压缩目录显示：home 下的路径用 ~ 代替
String abbreviateDir(String path, String home) {
  String stripSlash(String value) => value.length > 1 && value.endsWith('/') ? value.substring(0, value.length - 1) : value;
  final normalizedPath = stripSlash(path);
  final normalizedHome = stripSlash(home);
  if (normalizedHome.isEmpty) return normalizedPath;
  if (normalizedPath == normalizedHome) return '~';
  if (normalizedPath.startsWith('$normalizedHome/')) return '~${normalizedPath.substring(normalizedHome.length)}';
  return normalizedPath;
}

// 置顶块最前（不进日组），其余按 updatedAt 倒序后切日组；搜索命中标题（含「新对话」占位）
List<ConversationSection> buildSections(
  List<ConversationRecord> conversations, {
  String query = '',
  DateTime? now,
}) {
  final trimmed = query.trim().toLowerCase();
  final today = now ?? DateTime.now();
  final filtered =
      conversations
          .where((item) => trimmed.isEmpty || conversationTitle(item).toLowerCase().contains(trimmed))
          .toList()
        ..sort((a, b) => b.updatedAt.compareTo(a.updatedAt));
  final sections = <ConversationSection>[];
  final pinned = filtered.where((item) => item.pinned == true).toList();
  if (pinned.isNotEmpty) sections.add(ConversationSection(label: '置顶', conversations: pinned));
  final rest = filtered.where((item) => item.pinned != true).toList();
  for (final section in DaySection.values) {
    final members = rest
        .where((item) => daySection(DateTime.parse(item.updatedAt).toLocal(), today) == section)
        .toList();
    if (members.isNotEmpty) sections.add(ConversationSection(label: daySectionLabels[section]!, conversations: members));
  }
  return sections;
}
