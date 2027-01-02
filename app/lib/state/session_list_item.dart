import '../client/dto.dart';
import 'list_rules.dart';

/// 列表里的一种会话条目（外部对话或 DSH 会话）：列表行渲染、计数/搜索与选中候选共用同一份投影
sealed class SessionEntry {
  const SessionEntry();

  String get workspaceId;
  String get itemId;
  String get title;
  bool get pinned;
  bool get isDraft;
}

final class ConversationEntry extends SessionEntry {
  const ConversationEntry(this.record);

  final ConversationRecord record;

  @override
  String get workspaceId => record.workspaceId;

  @override
  String get itemId => record.id;

  @override
  String get title => record.title.isEmpty ? '新对话' : record.title;

  @override
  bool get pinned => record.pinned == true;

  @override
  bool get isDraft => isEmptyDraft(record);
}

final class DshEntry extends SessionEntry {
  const DshEntry(this.session, {required this.workspaceId});

  final SessionSummary session;

  @override
  final String workspaceId;

  @override
  String get itemId => session.sessionId;

  @override
  String get title => sessionTitle(session);

  @override
  bool get pinned => session.pinned == true;

  @override
  bool get isDraft => false;
}

/// 某机器人下的全部候选会话（含空草稿，供显式选中校验）
List<SessionEntry> sessionCandidatesOfWorkspace(
  AgentsState? appState,
  List<SessionSummary> dshSessions,
  String workspaceId,
) {
  final workspace = appState?.workspaces.byId(workspaceId);
  return [
    for (final item in appState?.conversations ?? const <ConversationRecord>[])
      if (item.workspaceId == workspaceId) ConversationEntry(item),
    if (workspace != null)
      for (final session in sessionsOfWorkspace(dshSessions, workspace)) DshEntry(session, workspaceId: workspace.id),
  ];
}

/// 会话列显示序：置顶对话 → 置顶 DSH 会话 → 其余对话（updatedAt 倒序）→ 其余 DSH 会话（宿主序），不含空草稿
List<SessionEntry> orderedWorkspaceEntries(
  WorkspaceRecord workspace,
  List<ConversationRecord> conversations,
  List<SessionSummary> dshSessions,
) {
  final botConversations =
      conversations.where((item) => item.workspaceId == workspace.id && !isEmptyDraft(item)).toList()
        ..sort((a, b) => b.updatedAt.compareTo(a.updatedAt));
  final dshEntries = [
    for (final session in sessionsOfWorkspace(dshSessions, workspace)) DshEntry(session, workspaceId: workspace.id),
  ];
  final convEntries = [for (final item in botConversations) ConversationEntry(item)];
  return [
    ...convEntries.where((item) => item.pinned),
    ...dshEntries.where((item) => item.pinned),
    ...convEntries.where((item) => !item.pinned),
    ...dshEntries.where((item) => !item.pinned),
  ];
}

/// 选中缺省回落候选：最近一条非空草稿外部对话优先，其次首个 DSH 会话
SessionEntry? defaultSessionCandidate(Iterable<SessionEntry> candidates) {
  final list = candidates.toList();
  final conversations = [for (final e in list.whereType<ConversationEntry>()) e.record]
    ..sort((a, b) => b.updatedAt.compareTo(a.updatedAt));
  final latest = conversations.where((item) => !isEmptyDraft(item)).firstOrNull;
  if (latest != null) return ConversationEntry(latest);
  return list.whereType<DshEntry>().firstOrNull;
}
