import '../../client/dto.dart';
import '../../state/list_rules.dart';

export '../../state/list_rules.dart';

enum DaySection { today, yesterday, thisWeek, earlier }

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

// 侧栏机器人消息列表的筛选；pending 看 /api/agents/state 的 pendingRequests（挂起的审批/提问）
enum ConversationFilter { all, running, pending }

const conversationFilterLabels = {
  ConversationFilter.all: '全部',
  ConversationFilter.running: '运行中',
  ConversationFilter.pending: '待确认',
};

bool matchesConversationFilter(ConversationRecord conversation, ConversationFilter filter, Map<String, int> pendingRequests) {
  return switch (filter) {
    ConversationFilter.all => true,
    ConversationFilter.running => conversation.status == 'running',
    ConversationFilter.pending => (pendingRequests[conversation.id] ?? 0) > 0,
  };
}

String conversationTitle(ConversationRecord conversation) =>
    conversation.title.isEmpty ? '新对话' : conversation.title;

// DSH 会话列表标题：有名字用名字，否则回落短 sessionId（去 session- 前缀取 12 字符）
String shortSessionId(String id) {
  final trimmed = id.startsWith('session-') ? id.substring(8) : id;
  return trimmed.length > 12 ? trimmed.substring(0, 12) : trimmed;
}

String sessionTitle(SessionSummary session) {
  final title = session.title;
  return title == null || title.isEmpty ? shortSessionId(session.sessionId) : title;
}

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

// 机器人消息列表的时间标签：今天 HH:mm、昨天、更早 MM-DD；非法时间串回空串
String formatListTime(String iso, {DateTime? now}) {
  final time = DateTime.tryParse(iso)?.toLocal();
  if (time == null) return '';
  final today = now ?? DateTime.now();
  String two(int value) => value.toString().padLeft(2, '0');
  return switch (daySection(time, today)) {
    DaySection.today => '${two(time.hour)}:${two(time.minute)}',
    DaySection.yesterday => '昨天',
    _ => '${two(time.month)}-${two(time.day)}',
  };
}

// 助手回复脚注的时间标签：「今天 HH:mm」「昨天 HH:mm」「MM-DD HH:mm」，跨年带年份
String formatMessageTime(DateTime time, {DateTime? now}) {
  final local = time.toLocal();
  final today = now ?? DateTime.now();
  String two(int value) => value.toString().padLeft(2, '0');
  final clock = '${two(local.hour)}:${two(local.minute)}';
  final day = switch (daySection(local, today)) {
    DaySection.today => '今天',
    DaySection.yesterday => '昨天',
    _ =>
      local.year == today.year
          ? '${two(local.month)}-${two(local.day)}'
          : '${local.year}-${two(local.month)}-${two(local.day)}',
  };
  return '$day $clock';
}

// 详情里的绝对时间（创建 / 更新）：YYYY-MM-DD HH:mm:ss，按本地时区
String formatDateTime(DateTime time) {
  final local = time.toLocal();
  String two(int value) => value.toString().padLeft(2, '0');
  return '${local.year}-${two(local.month)}-${two(local.day)} ${two(local.hour)}:${two(local.minute)}:${two(local.second)}';
}

// 记录里的 ISO 时间串 → formatDateTime；解析不了（旧数据、测试缺省）原样显示
String formatIsoTime(String iso) {
  final time = DateTime.tryParse(iso);
  return time == null ? iso : formatDateTime(time);
}

// 列表里压缩目录显示：home 下的路径用 ~ 代替
String abbreviateDir(String path, String home) {
  final normalizedPath = normalizeDirPath(path);
  final normalizedHome = normalizeDirPath(home);
  if (normalizedHome.isEmpty) return normalizedPath;
  if (normalizedPath == normalizedHome) return '~';
  if (normalizedPath.startsWith('$normalizedHome/')) return '~${normalizedPath.substring(normalizedHome.length)}';
  return normalizedPath;
}

// 输入区底注「本机 · 位置」：DSH 会话按工作目录认领机器人名，认领不到缩写路径，没目录则是引擎默认目录
String dshCaptionLocation(String? workingDirectory, List<WorkspaceRecord> workspaces, String home) {
  for (final workspace in workspaces) {
    if (ownsDirectory(workspace, workingDirectory)) return workspace.name;
  }
  if (workingDirectory == null || workingDirectory.isEmpty) return '引擎默认目录';
  return abbreviateDir(workingDirectory, home);
}
