import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../client/api.dart';
import '../client/dto.dart';
import 'dsh_session.dart' show dshSelectModelBody;

class DshSessionsNotifier extends AsyncNotifier<DshState> {
  @override
  Future<DshState> build() async => DshState.fromJson(await getJson('/api/dsh/state'));

  Future<void> refresh() async {
    state = await AsyncValue.guard(() async => DshState.fromJson(await getJson('/api/dsh/state')));
  }

  Future<SessionSummary> createSession({String? cwd}) async {
    final body = <String, dynamic>{};
    if (cwd != null && cwd.isNotEmpty) body['cwd'] = cwd;
    final map = await postJson('/api/dsh/session/create', body);
    final session = SessionSummary.fromJson(map['session'] as Map<String, dynamic>);
    await refresh();
    return session;
  }

  Future<void> selectModel(String sessionId, DshModelRef selection) async {
    await postJson('/api/dsh/selectModel', dshSelectModelBody(sessionId, selection));
  }

  // 行内管理都走宿主 RPC（归档 = dsh-Go 的删除语义，可撤销）；成功后重拉列表拿标题/置顶/归档集合
  Future<void> renameSession(String sessionId, String title) async {
    await postJson('/api/dsh/session/rename', {'sessionId': sessionId, 'title': title});
    await refresh();
  }

  Future<void> pinSession(String sessionId, bool pinned) async {
    await postJson('/api/dsh/session/pin', {'sessionId': sessionId, 'pinned': pinned});
    await refresh();
  }

  Future<void> archiveSession(String sessionId) async {
    await postJson('/api/dsh/session/archive', {'sessionId': sessionId});
    await refresh();
  }

  Future<void> unarchiveSession(String sessionId) async {
    await postJson('/api/dsh/session/unarchive', {'sessionId': sessionId});
    await refresh();
  }
}

final dshSessionsProvider = AsyncNotifierProvider<DshSessionsNotifier, DshState>(DshSessionsNotifier.new);
