import '../../client/dto.dart';
import 'list_groups.dart';

// 机器人 = 工作区：消息列表一行的聚合视图（最近对话、预览、时间、运行/待确认/未读）
class BotSummary {
  const BotSummary({
    required this.workspace,
    required this.conversations,
    required this.sessions,
    required this.preview,
    required this.timeLabel,
    required this.running,
    required this.pending,
    required this.unreadCount,
    this.latest,
  });

  final WorkspaceRecord workspace;
  // 该机器人下的非草稿对话（updatedAt 倒序）
  final List<ConversationRecord> conversations;
  // cwd 匹配该工作区路径的 DSH 会话（宿主顺序）
  final List<SessionSummary> sessions;
  final ConversationRecord? latest;
  final String preview;
  final String timeLabel;
  final bool running;
  final bool pending;
  final int unreadCount;

  int get conversationCount => conversations.length;
}

String _botPreview(ConversationRecord? latest, List<SessionSummary> sessions) {
  final preview = latest?.preview;
  if (preview != null && preview.isNotEmpty) return preview;
  if (latest != null) return latest.title.isEmpty ? '新对话' : latest.title;
  if (sessions.isNotEmpty) return sessionTitle(sessions.first);
  return '';
}

// 搜索命中任一：机器人名 / 路径 / 预览 / 任一对话标题 / 任一 DSH 会话标题或 cwd（分组后组内行也要能搜到）
bool _matches(WorkspaceRecord workspace, String preview, List<ConversationRecord> conversations, List<SessionSummary> sessions, String query) {
  if (workspace.name.toLowerCase().contains(query)) return true;
  if (workspace.path.toLowerCase().contains(query)) return true;
  if (preview.toLowerCase().contains(query)) return true;
  for (final item in conversations) {
    if (conversationTitle(item).toLowerCase().contains(query)) return true;
  }
  for (final session in sessions) {
    if (sessionTitle(session).toLowerCase().contains(query)) return true;
    if ((session.cwd ?? '').toLowerCase().contains(query)) return true;
  }
  return false;
}

// 单个机器人聚合（过滤与搜索由 buildBotSummaries 在外层做）
BotSummary buildBotSummary(
  WorkspaceRecord workspace,
  List<ConversationRecord> conversations, {
  List<SessionSummary> dshSessions = const [],
  Map<String, int> pendingRequests = const {},
  DateTime? now,
}) {
  final botConversations = conversations
      .where((item) => item.workspaceId == workspace.id && !isEmptyDraft(item))
      .toList()
    ..sort((a, b) => b.updatedAt.compareTo(a.updatedAt));
  final sessions = dshSessions.where((session) => sameDirPath(session.cwd, workspace.path)).toList();
  final latest = botConversations.firstOrNull;
  final running = botConversations.any((item) => matchesConversationFilter(item, ConversationFilter.running, pendingRequests));
  final pending = botConversations.any((item) => matchesConversationFilter(item, ConversationFilter.pending, pendingRequests));
  return BotSummary(
    workspace: workspace,
    conversations: botConversations,
    sessions: sessions,
    latest: latest,
    preview: _botPreview(latest, sessions),
    timeLabel: latest == null ? '' : formatListTime(latest.updatedAt, now: now),
    running: running,
    pending: pending,
    unreadCount: botConversations.where((item) => item.unread).length,
  );
}

// 每个工作区聚合成机器人消息行：过滤（运行中/待确认）先于搜索；置顶在前，其余按最近消息时间倒序（无消息按 addedAt）
List<BotSummary> buildBotSummaries(
  List<WorkspaceRecord> workspaces,
  List<ConversationRecord> conversations, {
  List<SessionSummary> dshSessions = const [],
  Map<String, int> pendingRequests = const {},
  ConversationFilter filter = ConversationFilter.all,
  String query = '',
  DateTime? now,
}) {
  final trimmed = query.trim().toLowerCase();
  final summaries = <BotSummary>[];
  for (final workspace in workspaces) {
    final summary = buildBotSummary(workspace, conversations, dshSessions: dshSessions, pendingRequests: pendingRequests, now: now);
    if (filter == ConversationFilter.running && !summary.running) continue;
    if (filter == ConversationFilter.pending && !summary.pending) continue;
    if (trimmed.isNotEmpty && !_matches(workspace, summary.preview, summary.conversations, summary.sessions, trimmed)) continue;
    summaries.add(summary);
  }
  int recency(BotSummary a, BotSummary b) =>
      (b.latest?.updatedAt ?? b.workspace.addedAt).compareTo(a.latest?.updatedAt ?? a.workspace.addedAt);
  final pinned = summaries.where((item) => item.workspace.pinned == true).toList()..sort(recency);
  final rest = summaries.where((item) => item.workspace.pinned != true).toList()..sort(recency);
  return [...pinned, ...rest];
}
