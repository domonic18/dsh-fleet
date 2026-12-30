import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'app_state.dart';
import 'conversation.dart';
import 'dsh_state.dart';
import 'session_selection.dart';

/// 当前选中会话的工作目录（对话取机器人目录，DSH 会话取宿主工作目录）与活动量；
/// 没有选中会话、或目录查不到时为 null
typedef SessionWorkspace = ({String path, int toolRevision, bool running});

final sessionWorkspaceProvider = Provider<SessionWorkspace?>((ref) {
  final selection = ref.watch(effectiveSelectionProvider);
  final conversationId = selection.conversationId;
  final sessionId = selection.sessionId;
  if (conversationId != null) {
    final path = ref.watch(
      appStateProvider.select((state) {
        final data = state.value;
        final record = data?.conversations.where((item) => item.id == conversationId).firstOrNull;
        return data?.workspaces.where((item) => item.id == record?.workspaceId).firstOrNull?.path;
      }),
    );
    // 条目数当修订号：时间线每多一条（工具收尾等）预览与文件树就该重读；按值订阅避免每帧重算
    final live = ref.watch(
      conversationProvider(conversationId).select(
        (state) => (toolRevision: state?.timeline?.entries.length ?? 0, running: state?.conversation?.status == 'running'),
      ),
    );
    return path == null ? null : (path: path, toolRevision: live.toolRevision, running: live.running);
  }
  if (sessionId != null) {
    final live = ref.watch(
      dshSessionProvider(sessionId).select(
        (state) => (
          path: state?.projection?.workingDirectory,
          toolRevision: state?.projection?.entries.length ?? 0,
          running: state?.projection?.running == true,
        ),
      ),
    );
    return live.path == null ? null : (path: live.path!, toolRevision: live.toolRevision, running: live.running);
  }
  return null;
});
