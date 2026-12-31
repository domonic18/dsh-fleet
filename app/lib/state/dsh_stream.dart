import 'dsh_protocol.dart';
import 'timeline.dart';

class DshAttempt {
  DshAttempt({required this.attemptId, this.turn, this.step});

  final String attemptId;
  final int? turn;
  final int? step;
  String? assistantId;
  String? reasoningId;
}

// assistant-stream 帧（start/chunk/end）→ 时间线流式条目；durable assistant/message 到达时 take() 收敛成终态
class DshStreamTracker {
  DshStreamTracker(this._timeline, this._onTurnLive);

  final Timeline _timeline;
  final void Function() _onTurnLive;
  final Map<String, DshAttempt> _attempts = {};
  final Map<String, String> _byStep = {};

  void applyFrame(Map<String, dynamic> frame) {
    switch (frame['type']) {
      case 'start':
        final attemptId = frame['attemptId'];
        if (attemptId is! String || attemptId.isEmpty) return;
        final attempt = DshAttempt(attemptId: attemptId, turn: intOf(frame['turn']), step: intOf(frame['step']));
        _attempts[attemptId] = attempt;
        if (attempt.turn != null && attempt.step != null) _byStep['${attempt.turn}:${attempt.step}'] = attemptId;
        _onTurnLive();
      case 'chunk':
        _applyChunk(frame);
      case 'end':
        _end(frame);
    }
  }

  void _applyChunk(Map<String, dynamic> frame) {
    final attempt = _attempts[frame['attemptId']];
    if (attempt == null) return;
    final chunk = asMap(frame['chunk']);
    final delta = chunk['text'];
    if (delta is! String || delta.isEmpty) return;
    if (chunk['type'] == 'reasoning-delta') {
      attempt.reasoningId ??= _open('stream-r-${attempt.attemptId}', ItemKind.reasoning);
      _timeline.appendDelta(attempt.reasoningId!, delta);
    } else if (chunk['type'] == 'text-delta') {
      attempt.assistantId ??= _open('stream-a-${attempt.attemptId}', ItemKind.assistant);
      _timeline.appendDelta(attempt.assistantId!, delta);
    }
  }

  String _open(String itemId, ItemKind kind) {
    _timeline.startItem(itemId: itemId, kind: kind);
    return itemId;
  }

  void _end(Map<String, dynamic> frame) {
    final attempt = _attempts[frame['attemptId']];
    if (attempt == null) return;
    final kind = asMap(frame['outcome'])['kind'];
    if (kind == 'abandoned') {
      _remove(attempt.assistantId);
      _remove(attempt.reasoningId);
    } else {
      // committed 兜底：正常路径由 assistant/message 事件收敛，这里把残留流式条目收尾
      for (final id in [attempt.assistantId, attempt.reasoningId]) {
        if (id != null) _timeline.finishItem(id, const ItemPatch(status: ItemStatus.done));
      }
    }
    _drop(attempt);
  }

  // 按 durable 事件的 turn:step 找到对应流式 attempt 并摘除（之后由调用方写终态）
  DshAttempt? take(int? turn, int? step) {
    if (turn == null || step == null) return null;
    final attemptId = _byStep['$turn:$step'];
    final attempt = attemptId == null ? null : _attempts[attemptId];
    if (attempt != null) _drop(attempt);
    return attempt;
  }

  void dropAll() {
    _attempts.clear();
    _byStep.clear();
  }

  void _drop(DshAttempt attempt) {
    _attempts.remove(attempt.attemptId);
    _byStep.removeWhere((_, id) => id == attempt.attemptId);
  }

  void _remove(String? itemId) {
    if (itemId != null) _timeline.removeItem(itemId);
  }
}
