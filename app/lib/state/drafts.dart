import 'package:flutter_riverpod/flutter_riverpod.dart';

/// 未发送的输入按会话留着：切走再回来文字还在（内存态，刷新即失）
class DraftsController extends Notifier<Map<String, String>> {
  @override
  Map<String, String> build() => const {};

  void set(String id, String text) {
    if (text.isEmpty) return discard(id);
    if (state[id] == text) return;
    state = {...state, id: text};
  }

  void discard(String id) {
    if (!state.containsKey(id)) return;
    state = {...state}..remove(id);
  }
}

final draftsProvider = NotifierProvider<DraftsController, Map<String, String>>(DraftsController.new);
