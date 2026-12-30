import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../client/dsh_api.dart' as dsh_api;
import '../client/dto.dart';

class DshSessionsNotifier extends AsyncNotifier<DshState> {
  @override
  Future<DshState> build() async => dsh_api.fetchDshState();

  Future<void> refresh() async {
    state = await AsyncValue.guard(() async => dsh_api.fetchDshState());
  }

  Future<SessionSummary> createSession({String? cwd}) async {
    final session = await dsh_api.createDshSession(cwd: cwd);
    await refresh();
    return session;
  }

  Future<void> selectModel(String sessionId, DshModelRef selection) => dsh_api.selectDshModel(sessionId, selection);

  // 行内管理都走宿主 RPC（归档 = dsh-Go 的删除语义，可撤销）；成功后重拉列表拿标题/置顶/归档集合
  Future<void> renameSession(String sessionId, String title) async {
    await dsh_api.renameDshSession(sessionId, title);
    await refresh();
  }

  Future<void> pinSession(String sessionId, bool pinned) async {
    await dsh_api.pinDshSession(sessionId, pinned);
    await refresh();
  }

  Future<void> archiveSession(String sessionId) async {
    await dsh_api.archiveDshSession(sessionId);
    await refresh();
  }

  Future<void> unarchiveSession(String sessionId) async {
    await dsh_api.unarchiveDshSession(sessionId);
    await refresh();
  }
}

final dshSessionsProvider = AsyncNotifierProvider<DshSessionsNotifier, DshState>(DshSessionsNotifier.new);
