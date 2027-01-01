import 'dart:async';
import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../client/dto.dart';
import '../client/prefs.dart';
import 'app_state.dart';
import 'conversation.dart';
import 'dsh_state.dart';
import 'list_rules.dart';

/// 当前选中的东西：还没有机器人 / 只选中机器人 / 一个外部对话 / 一个 DSH 会话。
/// 种类写在类型里，界面按穷举 switch 分派——以后多一种会话，漏一处就编译不过。
sealed class SessionRef {
  const SessionRef();

  /// 所属机器人；还没有机器人时为 null
  String? get workspaceId;

  /// 选中的是会话（外部对话或 DSH 会话），不只是机器人
  bool get isSession => this is ConversationSelection || this is DshSessionSelection;

  /// 选中的是不是这个对话 / 这个 DSH 会话
  bool selectsConversation(String id) =>
      this is ConversationSelection && (this as ConversationSelection).conversationId == id;

  bool selectsSession(String id) => this is DshSessionSelection && (this as DshSessionSelection).sessionId == id;
}

final class NoSelection extends SessionRef {
  const NoSelection();

  @override
  String? get workspaceId => null;

  @override
  bool operator ==(Object other) => other is NoSelection;

  @override
  int get hashCode => 0;
}

final class BotSelection extends SessionRef {
  const BotSelection(this.workspaceId);

  @override
  final String workspaceId;

  @override
  bool operator ==(Object other) => other is BotSelection && other.workspaceId == workspaceId;

  @override
  int get hashCode => workspaceId.hashCode;
}

final class ConversationSelection extends SessionRef {
  const ConversationSelection(this.workspaceId, this.conversationId);

  @override
  final String workspaceId;
  final String conversationId;

  @override
  bool operator ==(Object other) =>
      other is ConversationSelection && other.workspaceId == workspaceId && other.conversationId == conversationId;

  @override
  int get hashCode => Object.hash(workspaceId, conversationId);
}

final class DshSessionSelection extends SessionRef {
  const DshSessionSelection(this.workspaceId, this.sessionId);

  @override
  final String workspaceId;
  final String sessionId;

  @override
  bool operator ==(Object other) =>
      other is DshSessionSelection && other.workspaceId == workspaceId && other.sessionId == sessionId;

  @override
  int get hashCode => Object.hash(workspaceId, sessionId);
}

const _selectionKey = 'fleet.selection';

// 选中项落 localStorage：刷新后读回来再经 resolveSelection 校验（机器人 / 会话没了就回落）
String encodeSelection(SessionRef selection) => jsonEncode(switch (selection) {
  NoSelection() => const <String>[],
  BotSelection(:final workspaceId) => ['bot', workspaceId],
  ConversationSelection(:final workspaceId, :final conversationId) => ['conversation', workspaceId, conversationId],
  DshSessionSelection(:final workspaceId, :final sessionId) => ['session', workspaceId, sessionId],
});

// 认不出的内容（键被改坏、旧格式）按没存过处理
SessionRef decodeSelection(String? raw) {
  if (raw == null || raw.isEmpty) return const NoSelection();
  try {
    final parts = (jsonDecode(raw) as List).cast<String>();
    return switch (parts) {
      ['bot', final workspaceId] => BotSelection(workspaceId),
      ['conversation', final workspaceId, final conversationId] => ConversationSelection(workspaceId, conversationId),
      ['session', final workspaceId, final sessionId] => DshSessionSelection(workspaceId, sessionId),
      _ => const NoSelection(),
    };
  } catch (_) {
    return const NoSelection();
  }
}

// 选中项对着当前数据校验：机器人回退首个，会话缺省回落最近对话/首个 DSH 会话（显式选中的空草稿保留）
SessionRef resolveSelection(AgentsState? appState, List<SessionSummary> sessions, SessionRef selection) {
  final workspaces = appState?.workspaces ?? const <WorkspaceRecord>[];
  final workspace = workspaces.byId(selection.workspaceId) ?? workspaces.firstOrNull;
  if (workspace == null) return const NoSelection();
  final botConversations = appState!.conversations.where((item) => item.workspaceId == workspace.id).toList()
    ..sort((a, b) => b.updatedAt.compareTo(a.updatedAt));
  final botSessions = sessionsOfWorkspace(sessions, workspace);
  switch (selection) {
    case ConversationSelection(:final conversationId) when botConversations.any((item) => item.id == conversationId):
      return ConversationSelection(workspace.id, conversationId);
    case DshSessionSelection(:final sessionId) when botSessions.any((item) => item.sessionId == sessionId):
      return DshSessionSelection(workspace.id, sessionId);
    case _:
  }
  // 选中机器人时默认显示最近对话；没有对话回落该机器人的第一个 DSH 会话
  final latest = botConversations.where((item) => !isEmptyDraft(item)).firstOrNull;
  if (latest != null) return ConversationSelection(workspace.id, latest.id);
  final session = botSessions.firstOrNull;
  return session == null ? BotSelection(workspace.id) : DshSessionSelection(workspace.id, session.sessionId);
}

class SessionSelectionController extends Notifier<SessionRef> {
  // 删除时正打开的对话：撤销删除后重新打开；期间切走别处就作废
  String? _reopenOnRestore;

  @override
  SessionRef build() {
    _reopenOnRestore = null;
    return decodeSelection(readPref(_selectionKey));
  }

  void _apply(SessionRef next) {
    state = next;
    writePref(_selectionKey, encodeSelection(next));
  }

  void selectWorkspace(String id) => _switch(BotSelection(id));

  // 机器人缺省取会话自己所属的：只展开列表不选中时，state 里的机器人不是它
  void selectConversation(String id, {String? workspaceId}) {
    final owner = workspaceId ?? _conversationWorkspace(id) ?? state.workspaceId;
    _switch(owner == null ? const NoSelection() : ConversationSelection(owner, id));
  }

  void selectSession(String id, {String? workspaceId}) {
    final owner = workspaceId ?? _sessionWorkspace(id) ?? state.workspaceId;
    _switch(owner == null ? const NoSelection() : DshSessionSelection(owner, id));
  }

  String? _conversationWorkspace(String conversationId) =>
      ref.read(appStateProvider).value?.conversations.byId(conversationId)?.workspaceId;

  String? _sessionWorkspace(String sessionId) {
    final sessions = ref.read(dshStateProvider).value?.sessions;
    final cwd = sessions?.byId(sessionId)?.cwd;
    return ref.read(appStateProvider).value?.workspaces.where((item) => ownsDirectory(item, cwd)).firstOrNull?.id;
  }

  void forgetDeleted(String id) {
    final current = state;
    if (current is! ConversationSelection || current.conversationId != id) return;
    _reopenOnRestore = id;
    _apply(BotSelection(current.workspaceId));
  }

  void restoreDeleted(String id) {
    if (_reopenOnRestore != id) return;
    _reopenOnRestore = null;
    _apply(switch (state) {
      BotSelection(:final workspaceId) => ConversationSelection(workspaceId, id),
      _ => state,
    });
  }

  // 切换选中（机器人/对话/DSH 会话/新建）的公共收尾：丢掉空草稿、作废撤销重开，再应用变更
  void _switch(SessionRef next) {
    if (next == state) return;
    final current = state;
    _discardEmptyDraft(current is ConversationSelection ? current.conversationId : null);
    _reopenOnRestore = null;
    _apply(next);
  }

  // 切走时丢掉没发过消息的空草稿（软删，可撤销）。目录快照可能落后于发送：
  // 本地 SSE 已有回合在跑或已有条目就不删，避免把刚发出的消息连对话一起删掉
  void _discardEmptyDraft(String? id) {
    if (id == null) return;
    final draft = ref.read(appStateProvider).value?.conversations.byId(id);
    if (draft == null || !isEmptyDraft(draft)) return;
    final live = ref.read(conversationProvider(id));
    if (live?.conversation?.status == ConversationStatus.running || (live?.timeline?.entries.isNotEmpty ?? false)) {
      return;
    }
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

final sessionSelectionProvider = NotifierProvider<SessionSelectionController, SessionRef>(
  SessionSelectionController.new,
);

final effectiveSelectionProvider = Provider<SessionRef>(
  (ref) => resolveSelection(
    ref.watch(appStateProvider).value,
    ref.watch(dshStateProvider).value?.sessions ?? const <SessionSummary>[],
    ref.watch(sessionSelectionProvider),
  ),
);
