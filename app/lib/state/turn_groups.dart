import '../client/turn_usage.dart';
import 'timeline.dart';
import 'todo_list.dart';

/// 一个回合 = 用户消息 + 其后条目直到下一条用户消息或 turn-end；首条用户消息之前的孤立条目成隐式回合（user 为 null）。
/// 已结束回合把过程条目（推理/工具/审批/提问）折进 process，由摘要卡承载；运行中回合全部留在 visible。
class TurnGroup {
  const TurnGroup({
    required this.user,
    required this.visible,
    required this.process,
    required this.finished,
    this.end,
    this.todos,
  });

  final UserEntry? user;
  final List<TimelineEntry> visible;
  final List<ItemEntry> process;
  final bool finished;
  final TurnEndEntry? end;
  // 本回合最后一次 TodoWrite 解析出的清单；新回合没有 TodoWrite 时为 null（TODO 条随之收起）
  final List<TodoItem>? todos;

  int get toolCount =>
      [...visible.whereType<ItemEntry>(), ...process].where((entry) => entry.item.kind == ItemKind.tool).length;
  int get messageCount => visible.whereType<ItemEntry>().where((entry) => entry.item.kind == ItemKind.assistant).length;
  int get approvalCount => process.where((entry) => entry.item.kind == ItemKind.approval).length;
  TurnUsage? get usage => end?.usage;
  DateTime? get endedAt => end?.endedAt;

  // error 条目或 failed/error 状态优先；其次非审批/提问条目的 interrupted/cancelled；再看 turn-end；否则 ok
  TurnStatus get status {
    final items = [...visible.whereType<ItemEntry>(), ...process];
    for (final entry in items) {
      if (entry.item.kind == ItemKind.error || entry.item.status.isFailure) return TurnStatus.error;
    }
    if (end?.status == TurnStatus.error) return TurnStatus.error;
    for (final entry in items) {
      final item = entry.item;
      if (item.kind.isRequest) continue;
      if (item.status == ItemStatus.interrupted) return TurnStatus.interrupted;
      if (item.status == ItemStatus.cancelled) return TurnStatus.cancelled;
    }
    if (end?.status == TurnStatus.cancelled) return TurnStatus.cancelled;
    return TurnStatus.ok;
  }
}

List<TurnGroup> groupTurns(List<TimelineEntry> entries, {required bool conversationRunning}) {
  final turns = <(UserEntry?, List<TimelineEntry>)>[];
  UserEntry? user;
  var bucket = <TimelineEntry>[];
  void push() {
    if (user != null || bucket.isNotEmpty) turns.add((user, bucket));
    user = null;
    bucket = [];
  }

  for (final entry in entries) {
    if (entry is UserEntry) {
      push();
      user = entry;
    } else if (entry is TurnEndEntry) {
      bucket.add(entry);
      push();
    } else {
      bucket.add(entry);
    }
  }
  push();

  // 只折叠已结束回合；最后一回合仍在跑或还挂着待处理请求时全展开，避免把待审批项藏进折叠
  final groups = <TurnGroup>[];
  for (var i = 0; i < turns.length; i++) {
    final (turnUser, items) = turns[i];
    final end = items.whereType<TurnEndEntry>().lastOrNull;
    final pendingRequest = items.whereType<ItemEntry>().any(
      (entry) => entry.item.kind.isRequest && entry.item.status == ItemStatus.pending,
    );
    final finished = end != null || i < turns.length - 1 || (!conversationRunning && !pendingRequest);
    final visible = <TimelineEntry>[];
    final process = <ItemEntry>[];
    List<TodoItem>? todos;
    for (final entry in items) {
      if (entry is ItemEntry && entry.item.kind == ItemKind.tool && entry.item.toolName == 'TodoWrite') {
        final parsed = parseTodos(entry.item.input);
        if (parsed != null) todos = parsed;
      }
      if (entry is TurnEndEntry) continue;
      if (finished && entry is ItemEntry && entry.item.kind.isProcess) {
        process.add(entry);
      } else {
        visible.add(entry);
      }
    }
    groups.add(
      TurnGroup(user: turnUser, visible: visible, process: process, finished: finished, end: end, todos: todos),
    );
  }
  return groups;
}

// 可重试的回合：最后一回合已结束、失败/取消/被中断、带用户消息，且会话不在跑（在跑时服务端会 409）
TurnGroup? retryableGroup(List<TurnGroup> groups, {required bool conversationRunning}) {
  if (conversationRunning) return null;
  final last = groups.lastOrNull;
  if (last == null || !last.finished || last.user == null || last.status == TurnStatus.ok) return null;
  return last;
}
