import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../client/dto.dart';
import 'app_state.dart';
import 'conversation.dart';
import 'dsh_state.dart';
import 'list_rules.dart';

typedef SessionSelection = ({String? workspaceId, String? conversationId, String? sessionId});

typedef ResolvedSelection = ({String? workspaceId, String? conversationId, String? sessionId});

// 选中项对着当前数据校验：机器人回退首个，会话缺省回落最近对话/首个 DSH 会话（显式选中的空草稿保留）
ResolvedSelection resolveSelection(AgentsState? appState, List<SessionSummary> sessions, SessionSelection selection) {
  final workspaces = appState?.workspaces ?? const <WorkspaceRecord>[];
  final workspaceId = workspaces.any((item) => item.id == selection.workspaceId) ? selection.workspaceId : workspaces.firstOrNull?.id;
  final workspace = workspaces.where((item) => item.id == workspaceId).firstOrNull;
  final botConversations = workspace == null
      ? const <ConversationRecord>[]
      : (appState!.conversations.where((item) => item.workspaceId == workspace.id).toList()
          ..sort((a, b) => b.updatedAt.compareTo(a.updatedAt)));
  final botSessions = workspace == null
      ? const <SessionSummary>[]
      : sessions.where((session) => sameDirPath(session.cwd, workspace.path)).toList();
  final conversationId = selection.conversationId;
  if (conversationId != null && botConversations.any((item) => item.id == conversationId)) {
    return (workspaceId: workspaceId, conversationId: conversationId, sessionId: null);
  }
  final sessionId = selection.sessionId;
  if (sessionId != null && botSessions.any((item) => item.sessionId == sessionId)) {
    return (workspaceId: workspaceId, conversationId: null, sessionId: sessionId);
  }
  // 选中机器人时默认显示最近对话；没有对话回落该机器人的第一个 DSH 会话
  final latest = botConversations.where((item) => !isEmptyDraft(item)).firstOrNull;
  return (workspaceId: workspaceId, conversationId: latest?.id, sessionId: latest == null ? botSessions.firstOrNull?.sessionId : null);
}

class SessionSelectionController extends Notifier<SessionSelection> {
  // 删除时正打开的对话：撤销删除后重新打开；期间切走别处就作废
  String? _reopenOnRestore;

  @override
  SessionSelection build() {
    _reopenOnRestore = null;
    return (workspaceId: null, conversationId: null, sessionId: null);
  }

  void selectWorkspace(String id) => _switch((workspaceId: id, conversationId: null, sessionId: null));

  // 机器人缺省取会话自己所属的：组可以只展开不选中，此时 state 里的机器人不是它
  void selectConversation(String id, {String? workspaceId}) => _switch((
    workspaceId: workspaceId ?? _conversationWorkspace(id) ?? state.workspaceId,
    conversationId: id,
    sessionId: null,
  ));

  void selectSession(String id, {String? workspaceId}) => _switch((
    workspaceId: workspaceId ?? _sessionWorkspace(id) ?? state.workspaceId,
    conversationId: null,
    sessionId: id,
  ));

  String? _conversationWorkspace(String conversationId) =>
      ref.read(appStateProvider).value?.conversations.where((item) => item.id == conversationId).firstOrNull?.workspaceId;

  String? _sessionWorkspace(String sessionId) {
    final cwd = ref.read(dshSessionsProvider).value?.sessions.where((item) => item.sessionId == sessionId).firstOrNull?.cwd;
    if (cwd == null) return null;
    return ref.read(appStateProvider).value?.workspaces.where((item) => sameDirPath(cwd, item.path)).firstOrNull?.id;
  }

  void select({String? workspaceId, String? conversationId, String? sessionId}) =>
      _switch((workspaceId: workspaceId, conversationId: conversationId, sessionId: sessionId));

  void forgetDeleted(String id) {
    if (id != state.conversationId) return;
    _reopenOnRestore = id;
    state = (workspaceId: state.workspaceId, conversationId: null, sessionId: null);
  }

  void restoreDeleted(String id) {
    if (_reopenOnRestore != id) return;
    _reopenOnRestore = null;
    state = (workspaceId: state.workspaceId, conversationId: id, sessionId: null);
  }

  // 切换选中（机器人/对话/DSH 会话/新建）的公共收尾：丢掉空草稿、作废撤销重开，再应用变更
  void _switch(SessionSelection next) {
    if (next == state) return;
    _discardEmptyDraft(state.conversationId);
    _reopenOnRestore = null;
    state = next;
  }

  // 切走时丢掉没发过消息的空草稿（软删，可撤销）。目录快照可能落后于发送：
  // 本地 SSE 已有回合在跑或已有条目就不删，避免把刚发出的消息连对话一起删掉
  void _discardEmptyDraft(String? id) {
    if (id == null) return;
    final draft = ref.read(appStateProvider).value?.conversations.where((item) => item.id == id).firstOrNull;
    if (draft == null || !isEmptyDraft(draft)) return;
    final live = ref.read(conversationProvider(id));
    if (live?.conversation?.status == 'running' || (live?.timeline?.entries.isNotEmpty ?? false)) return;
    unawaited(_discard(id));
  }

  Future<void> _discard(String id) async {
    try {
      await ref.read(appStateProvider.notifier).deleteConversation(id);
    } catch (_) {
      /* 删不掉就留着：服务端一天后自动清理 */
    }
  }
}

final sessionSelectionProvider = NotifierProvider<SessionSelectionController, SessionSelection>(SessionSelectionController.new);

final effectiveSelectionProvider = Provider<ResolvedSelection>((ref) => resolveSelection(
      ref.watch(appStateProvider).value,
      ref.watch(dshSessionsProvider).value?.sessions ?? const <SessionSummary>[],
      ref.watch(sessionSelectionProvider),
    ));
