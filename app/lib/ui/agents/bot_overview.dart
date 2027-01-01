import '../../client/dto.dart';
import 'list_groups.dart';

/// 机器人下的一种会话：外部对话或 DSH 会话。侧栏的预览 / 搜索 / 计数 / 排序只跟这个类型打交道
sealed class SessionEntry {
  const SessionEntry();

  String get title;
  bool get pinned;
}

final class ConversationEntry extends SessionEntry {
  const ConversationEntry(this.record);

  final ConversationRecord record;

  @override
  String get title => conversationTitle(record);

  @override
  bool get pinned => record.pinned == true;
}

final class DshEntry extends SessionEntry {
  const DshEntry(this.session);

  final SessionSummary session;

  @override
  String get title => sessionTitle(session);

  @override
  bool get pinned => session.pinned == true;
}

// 机器人 = 工作区：消息列表一行的聚合视图（最近对话、预览、时间、运行/待确认/未读）
class BotSummary {
  const BotSummary({
    required this.workspace,
    required this.entries,
    required this.preview,
    required this.timeLabel,
    required this.running,
    required this.pending,
    required this.unreadCount,
    this.latest,
  });

  final WorkspaceRecord workspace;
  // 该机器人下的会话（不含空草稿），已按会话列的显示顺序排好：
  // 置顶对话 → 置顶 DSH 会话 → 其余对话（updatedAt 倒序）→ 其余 DSH 会话（宿主序）
  final List<SessionEntry> entries;
  final ConversationRecord? latest;
  final String preview;
  final String timeLabel;
  final bool running;
  final bool pending;
  final int unreadCount;

  int get sessionCount => entries.length;
}

String _botPreview(ConversationRecord? latest, List<SessionEntry> entries) {
  final preview = latest?.preview;
  if (preview != null && preview.isNotEmpty) return preview;
  if (latest != null) return conversationTitle(latest);
  final session = entries.whereType<DshEntry>().firstOrNull;
  return session == null ? '' : session.title;
}

// 搜索命中任一：机器人名 / 路径 / 预览 / 任一对话标题 / 任一 DSH 会话标题或 cwd
bool _matches(WorkspaceRecord workspace, String preview, List<SessionEntry> entries, String query) {
  if (workspace.name.toLowerCase().contains(query)) return true;
  if (workspace.path.toLowerCase().contains(query)) return true;
  if (preview.toLowerCase().contains(query)) return true;
  for (final entry in entries) {
    if (entry.title.toLowerCase().contains(query)) return true;
    if (entry is DshEntry && (entry.session.cwd ?? '').toLowerCase().contains(query)) return true;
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
  final botConversations =
      conversations.where((item) => item.workspaceId == workspace.id && !isEmptyDraft(item)).toList()
        ..sort((a, b) => b.updatedAt.compareTo(a.updatedAt));
  final sessions = sessionsOfWorkspace(dshSessions, workspace);
  final latest = botConversations.firstOrNull;
  final running = botConversations.any(
    (item) => matchesConversationFilter(item, ConversationFilter.running, pendingRequests),
  );
  final pending = botConversations.any(
    (item) => matchesConversationFilter(item, ConversationFilter.pending, pendingRequests),
  );
  return BotSummary(
    workspace: workspace,
    entries: [
      for (final item in botConversations.where((item) => item.pinned == true)) ConversationEntry(item),
      for (final item in sessions.where((item) => item.pinned == true)) DshEntry(item),
      for (final item in botConversations.where((item) => item.pinned != true)) ConversationEntry(item),
      for (final item in sessions.where((item) => item.pinned != true)) DshEntry(item),
    ],
    latest: latest,
    preview: _botPreview(latest, [for (final session in sessions) DshEntry(session)]),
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
    final summary = buildBotSummary(
      workspace,
      conversations,
      dshSessions: dshSessions,
      pendingRequests: pendingRequests,
      now: now,
    );
    if (filter == ConversationFilter.running && !summary.running) continue;
    if (filter == ConversationFilter.pending && !summary.pending) continue;
    if (trimmed.isNotEmpty && !_matches(workspace, summary.preview, summary.entries, trimmed)) continue;
    summaries.add(summary);
  }
  int recency(BotSummary a, BotSummary b) =>
      (b.latest?.updatedAt ?? b.workspace.addedAt).compareTo(a.latest?.updatedAt ?? a.workspace.addedAt);
  final pinned = summaries.where((item) => item.workspace.pinned == true).toList()..sort(recency);
  final rest = summaries.where((item) => item.workspace.pinned != true).toList()..sort(recency);
  return [...pinned, ...rest];
}
