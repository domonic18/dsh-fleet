import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../client/dto.dart';
import 'app_state.dart';
import 'conversation.dart';
import 'timeline.dart' show finishedToolsIn;
import 'dsh_state.dart';
import 'session_selection.dart';

/// 当前选中会话的工作目录（对话取机器人目录，DSH 会话取宿主工作目录）与活动量；
/// 没有选中会话、或目录查不到时为 null
typedef SessionWorkspace = ({String path, int finishedTools, bool running});

final sessionWorkspaceProvider = Provider<SessionWorkspace?>((ref) {
  final selection = ref.watch(effectiveSelectionProvider);
  switch (selection) {
    case ConversationSelection(:final conversationId):
      final path = ref.watch(
        appStateProvider.select((state) {
          final data = state.value;
          final record = data?.conversations.where((item) => item.id == conversationId).firstOrNull;
          return data?.workspaces.where((item) => item.id == record?.workspaceId).firstOrNull?.path;
        }),
      );
      // 工具收尾才是「文件可能刚被改」的时刻（item-start 时还没落盘）：预览与文件树都按已收尾工具数重读
      final live = ref.watch(
        conversationProvider(conversationId).select(
          (state) => (finishedTools: finishedToolsIn(state?.timeline?.entries ?? const []), running: state?.conversation?.status == ConversationStatus.running),
        ),
      );
      return path == null ? null : (path: path, finishedTools: live.finishedTools, running: live.running);
    case DshSessionSelection(:final sessionId):
      final live = ref.watch(
        dshSessionProvider(sessionId).select(
          (state) => (
            path: state?.projection?.workingDirectory,
            finishedTools: finishedToolsIn(state?.projection?.entries ?? const []),
            running: state?.projection?.running == true,
          ),
        ),
      );
      return live.path == null ? null : (path: live.path!, finishedTools: live.finishedTools, running: live.running);
    case NoSelection() || BotSelection():
      return null;
  }
});
