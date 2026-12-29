import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../client/api.dart';
import '../client/dto.dart';
import 'app_notifications.dart';

class AppStateNotifier extends AsyncNotifier<AgentsState> {
  @override
  Future<AgentsState> build() async => AgentsState.fromJson(await getJson('/api/agents/state'));

  // 快照收敛时对照旧值派发系统通知（回合收尾 / 待审批数增加）
  AgentsState _apply(AgentsState next) {
    final previous = state.value;
    if (previous != null) {
      for (final notice in notifyTransitions(previous, next)) {
        ref.read(appNotificationsProvider).deliver(notice);
      }
    }
    return next;
  }

  // 动作成功后重拉 state，不做乐观更新
  Future<void> refresh() async {
    state = await AsyncValue.guard(() async => _apply(AgentsState.fromJson(await getJson('/api/agents/state'))));
  }

  // 后台同步（如对话状态翻转）：失败保留旧快照，不把页面打成错误态
  Future<void> sync() async {
    try {
      state = AsyncData(_apply(AgentsState.fromJson(await getJson('/api/agents/state'))));
    } catch (_) {
      /* 下次状态翻转再试 */
    }
  }

  // 创建机器人：名称/头像按需补一次 update（name 空串用默认目录名）
  Future<WorkspaceRecord> addWorkspace(String path, {String? name, String? avatarIcon, String? avatarColor}) async {
    final map = await postJson('/api/agents/workspace/add', {'path': path});
    var workspace = WorkspaceRecord.fromJson(map['workspace'] as Map<String, dynamic>);
    final trimmed = name?.trim() ?? '';
    final body = <String, dynamic>{'id': workspace.id};
    if (trimmed.isNotEmpty && trimmed != workspace.name) body['name'] = trimmed;
    if (avatarIcon != null) body['avatarIcon'] = avatarIcon;
    if (avatarColor != null) body['avatarColor'] = avatarColor;
    if (body.length > 1) {
      final updated = await postJson('/api/agents/workspace/update', body);
      workspace = WorkspaceRecord.fromJson(updated['workspace'] as Map<String, dynamic>);
    }
    await refresh();
    return workspace;
  }

  Future<void> removeWorkspace(String id) async {
    await postJson('/api/agents/workspace/remove', {'id': id});
    await refresh();
  }

  // group/avatar 传空串 = 清除，不传 = 不改（镜像 server update 语义）
  Future<void> updateWorkspace(
    String id, {
    String? name,
    bool? pinned,
    String? group,
    String? avatarIcon,
    String? avatarColor,
  }) async {
    final body = <String, dynamic>{'id': id};
    if (name != null) body['name'] = name;
    if (pinned != null) body['pinned'] = pinned;
    if (group != null) body['group'] = group;
    if (avatarIcon != null) body['avatarIcon'] = avatarIcon;
    if (avatarColor != null) body['avatarColor'] = avatarColor;
    await postJson('/api/agents/workspace/update', body);
    await refresh();
  }

  Future<ConversationRecord> createConversation({
    required String workspaceId,
    required String agentId,
    String? model,
    String? permissionMode,
    String? effort,
  }) async {
    final body = <String, dynamic>{'workspaceId': workspaceId, 'agentId': agentId};
    if (model != null) body['model'] = model;
    if (permissionMode != null) body['permissionMode'] = permissionMode;
    if (effort != null) body['effort'] = effort;
    final map = await postJson('/api/agents/conversation/create', body);
    await refresh();
    return ConversationRecord.fromJson(map['conversation'] as Map<String, dynamic>);
  }

  // 空串 = 清除配置，null = 不改（镜像 server configure 语义）
  Future<void> configureConversation(String conversationId, {String? model, String? permissionMode, String? effort}) async {
    final body = <String, dynamic>{'conversationId': conversationId};
    if (model != null) body['model'] = model;
    if (permissionMode != null) body['permissionMode'] = permissionMode;
    if (effort != null) body['effort'] = effort;
    await postJson('/api/agents/conversation/configure', body);
    await refresh();
  }

  Future<void> renameConversation(String conversationId, String title) async {
    await postJson('/api/agents/conversation/rename', {'conversationId': conversationId, 'title': title});
    await refresh();
  }

  Future<void> pinConversation(String conversationId, bool pinned) async {
    await postJson('/api/agents/conversation/pin', {'conversationId': conversationId, 'pinned': pinned});
    await refresh();
  }

  // 软删：7 天内可经 restoreConversation 撤销，到期由服务端硬删
  Future<void> deleteConversation(String conversationId) async {
    await postJson('/api/agents/conversation/delete', {'conversationId': conversationId});
    await refresh();
  }

  Future<void> restoreConversation(String conversationId) async {
    await postJson('/api/agents/conversation/restore', {'conversationId': conversationId});
    await refresh();
  }

  // 已读：服务端把 lastSeenAt 追平 updatedAt，这里只换那一条记录，不重拉整个快照
  Future<void> markSeen(String conversationId) async {
    try {
      final map = await postJson('/api/agents/conversation/markSeen', {'conversationId': conversationId});
      final record = ConversationRecord.fromJson(map['conversation'] as Map<String, dynamic>);
      final current = state.value;
      if (current != null) state = AsyncData(current.replaceConversation(record));
    } catch (_) {
      /* 标不上就留未读，下次打开再试 */
    }
  }
}

final appStateProvider = AsyncNotifierProvider<AppStateNotifier, AgentsState>(AppStateNotifier.new);

class DirEntry {
  const DirEntry({required this.name, required this.path});

  final String name;
  final String path;
}

class DirListing {
  const DirListing({required this.path, required this.dirs, this.parent});

  final String path;
  final String? parent;
  final List<DirEntry> dirs;
}

// 空路径 = home；目录浏览每进一级换一个 path 重新 watch
final fsListProvider = FutureProvider.autoDispose.family<DirListing, String>((ref, path) async {
  final map = await postJson('/api/agents/fs/list', path.isEmpty ? <String, dynamic>{} : {'path': path});
  return DirListing(
    path: map['path'] as String,
    parent: map['parent'] as String?,
    dirs: (map['dirs'] as List)
        .map((item) => DirEntry(name: item['name'] as String, path: item['path'] as String))
        .toList(),
  );
});
