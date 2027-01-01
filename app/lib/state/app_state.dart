import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../client/agents_api.dart' as agents_api;
import '../client/dto.dart';
import '../client/json_equal.dart';
import 'app_notifications.dart';

// 快照里有对话在跑时轮询目录的间隔：没打开的对话回合结束没有 SSE 可听，靠轮询收敛
const stateSyncInterval = Duration(seconds: 3);

class AppStateController extends AsyncNotifier<AgentsState> {
  Timer? _polling;
  // 上一份快照的原始 JSON 与请求序号：轮询拿回同样的内容就不换状态实例，
  // 更早发出的请求迟到也不许盖掉已应用的新快照
  Map<String, dynamic>? _lastSnapshot;
  int _requested = 0;
  int _applied = 0;
  bool _syncInFlight = false;

  @override
  Future<AgentsState> build() async {
    ref.onDispose(() => _polling?.cancel());
    _lastSnapshot = null;
    return (await _fetchChanges(initial: true)) ?? AgentsState.fromJson(_lastSnapshot!);
  }

  // 快照收敛时对照旧值派发系统通知（回合收尾 / 待审批数增加）
  AgentsState _apply(AgentsState previous, AgentsState next) {
    for (final notice in notifyTransitions(previous, next)) {
      ref.read(appNotificationsProvider).deliver(notice);
    }
    return next;
  }

  // 目录快照的数据源，单独成方法便于测试替换
  Future<Map<String, dynamic>> fetchState() => agents_api.fetchAgentsStateJson();

  // 目录有变才返回新状态，没变返回 null：DTO 没有值相等，换个内容相同的新实例会让整状态订阅方白重建一轮
  Future<AgentsState?> _fetchChanges({bool initial = false}) async {
    final ticket = ++_requested;
    final raw = await fetchState();
    if (ticket < _applied) return null;
    // 页面还在错误态时内容「没变」也得换回数据态
    final clean = state.hasValue && !state.hasError;
    if (!initial && clean && _lastSnapshot != null && jsonEquals(_lastSnapshot, raw)) return null;
    final next = AgentsState.fromJson(raw);
    // 首次构建时 state 还没落下，没有旧值可比
    final previous = initial ? null : state.value;
    _lastSnapshot = raw;
    _applied = ticket;
    _syncPolling(next);
    return previous == null ? next : _apply(previous, next);
  }

  // 有回合在跑就定时重拉，全空闲即停：目录收敛是状态层的事，不挂在页面生命周期上
  void _syncPolling(AgentsState next) {
    final running = next.conversations.any((item) => item.status == ConversationStatus.running);
    if (running == (_polling != null)) return;
    if (!running) {
      _polling!.cancel();
      _polling = null;
      return;
    }
    _polling = Timer.periodic(stateSyncInterval, (_) => unawaited(sync()));
  }

  // 动作成功后重拉 state，不做乐观更新；拉不到才把页面打成错误态
  Future<void> refresh() async {
    state = await AsyncValue.guard(() async => (await _fetchChanges()) ?? state.requireValue);
  }

  // 后台同步（如对话状态翻转）：失败保留旧快照，不把页面打成错误态
  Future<void> sync() async {
    if (_syncInFlight) return;
    _syncInFlight = true;
    try {
      final next = await _fetchChanges();
      if (next != null) state = AsyncData(next);
    } catch (_) {
      /* 下次再试 */
    } finally {
      _syncInFlight = false;
    }
  }

  // 创建机器人：名称/头像按需补一次 update（name 空串用默认目录名）
  Future<WorkspaceRecord> addWorkspace(
    String path, {
    String? name,
    String? avatarIcon,
    String? avatarColor,
    String? deviceId,
  }) async {
    var workspace = await agents_api.addWorkspace(path, deviceId: deviceId);
    final trimmed = name?.trim() ?? '';
    final renamed = trimmed.isNotEmpty && trimmed != workspace.name;
    if (renamed || avatarIcon != null || avatarColor != null) {
      workspace = await agents_api.updateWorkspace(
        workspace.id,
        name: renamed ? trimmed : null,
        avatarIcon: avatarIcon,
        avatarColor: avatarColor,
      );
    }
    await refresh();
    return workspace;
  }

  Future<void> removeWorkspace(String id) async {
    await agents_api.removeWorkspace(id);
    await refresh();
  }

  // 名称/头像传空串 = 清除，不传 = 不改（镜像 server update 语义）
  Future<void> updateWorkspace(String id, {String? name, bool? pinned, String? avatarIcon, String? avatarColor}) async {
    await agents_api.updateWorkspace(id, name: name, pinned: pinned, avatarIcon: avatarIcon, avatarColor: avatarColor);
    await refresh();
  }

  Future<ConversationRecord> createConversation({
    required String workspaceId,
    required String agentId,
    String? model,
    String? permissionMode,
    String? effort,
  }) async {
    final conversation = await agents_api.createConversation(
      workspaceId: workspaceId,
      agentId: agentId,
      model: model,
      permissionMode: permissionMode,
      effort: effort,
    );
    await refresh();
    return conversation;
  }

  // 空串 = 清除配置，null = 不改（镜像 server configure 语义）
  Future<void> configureConversation(
    String conversationId, {
    String? model,
    String? permissionMode,
    String? effort,
  }) async {
    await agents_api.configureConversation(
      conversationId,
      model: model,
      permissionMode: permissionMode,
      effort: effort,
    );
    await refresh();
  }

  Future<void> renameConversation(String conversationId, String title) async {
    await agents_api.renameConversation(conversationId, title);
    await refresh();
  }

  Future<void> pinConversation(String conversationId, bool pinned) async {
    await agents_api.pinConversation(conversationId, pinned);
    await refresh();
  }

  // 软删：7 天内可经 restoreConversation 撤销，到期由服务端硬删
  Future<void> deleteConversation(String conversationId) async {
    await agents_api.deleteConversation(conversationId);
    await refresh();
  }

  Future<void> restoreConversation(String conversationId) async {
    await agents_api.restoreConversation(conversationId);
    await refresh();
  }

  // 已读：服务端把 lastSeenAt 追平 updatedAt，这里只换那一条记录，不重拉整个快照
  Future<void> markSeen(String conversationId) async {
    try {
      final record = await agents_api.markConversationSeen(conversationId);
      final current = state.value;
      if (current != null) state = AsyncData(current.replaceConversation(record));
    } catch (_) {
      /* 标不上就留未读，下次打开再试 */
    }
  }
}

final appStateProvider = AsyncNotifierProvider<AppStateController, AgentsState>(AppStateController.new);
