import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../client/dto.dart';
import '../client/dto_native.dart';
import 'app_state.dart';

typedef NativeSessionFetcher = Future<List<NativeClaudeSession>> Function(String workspaceId);
typedef NativeSessionImporter = Future<ConversationRecord> Function({
  required String workspaceId,
  required String sessionId,
});

typedef NativeClaudeQuery = ({String workspaceId, NativeSessionFetcher fetcher, NativeSessionImporter importer});

class NativeClaudeListState {
  const NativeClaudeListState({this.items = const [], this.loading = false, this.busyId});

  final List<NativeClaudeSession> items;
  final bool loading;
  final String? busyId;

  NativeClaudeListState copyWith({
    List<NativeClaudeSession>? items,
    bool? loading,
    String? busyId,
    bool clearBusy = false,
  }) => NativeClaudeListState(
    items: items ?? this.items,
    loading: loading ?? this.loading,
    busyId: clearBusy ? null : (busyId ?? this.busyId),
  );
}

/// 「Claude Code 历史」拉取与导入状态：生命周期归 Riverpod，不再散落在列表组件里
class NativeClaudeListController extends Notifier<NativeClaudeListState> {
  NativeClaudeListController(this.query);

  final NativeClaudeQuery query;

  @override
  NativeClaudeListState build() {
    unawaited(Future<void>.microtask(load));
    return const NativeClaudeListState();
  }

  Future<void> load() async {
    if (state.loading) return;
    state = state.copyWith(loading: true);
    try {
      final items = await query.fetcher(query.workspaceId);
      if (ref.mounted) state = state.copyWith(items: items, loading: false);
    } on Object {
      // 扫描失败不打断会话列：保留已加载项，下次刷新再试
      if (ref.mounted) state = state.copyWith(loading: false);
    }
  }

  Future<ConversationRecord> importSession(NativeClaudeSession item) async {
    state = state.copyWith(busyId: item.sessionId);
    try {
      final imported = await query.importer(workspaceId: query.workspaceId, sessionId: item.sessionId);
      await load();
      if (ref.mounted) await ref.read(appStateProvider.notifier).refresh();
      return imported;
    } finally {
      if (ref.mounted) state = state.copyWith(clearBusy: true);
    }
  }
}

final nativeClaudeListProvider = NotifierProvider.autoDispose
    .family<NativeClaudeListController, NativeClaudeListState, NativeClaudeQuery>(NativeClaudeListController.new);
