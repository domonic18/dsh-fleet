import 'package:material_ui/material_ui.dart';

// 桌面端整宽横条太抢眼：提示收窄居中、按字数限时（1–2 秒），撤销提示给固定窗口
const noticeWidth = 380.0;
const undoNoticeWindow = Duration(seconds: 5);

// 粗估朗读时长：CJK 记 2 单位，其余 1 单位
Duration noticeDuration(String text) {
  var units = 0;
  for (final rune in text.runes) {
    units += rune >= 0x2E80 ? 2 : 1;
  }
  return Duration(milliseconds: (700 + units * 30).clamp(1000, 2000));
}

extension FleetNotices on ScaffoldMessengerState {
  void showNotice(String text) {
    _replace(_noticeBar(text));
  }

  void showUndoNotice(String text, {required VoidCallback onUndo, String undoLabel = '撤销'}) {
    _replace(
      _noticeBar(
        text,
        duration: undoNoticeWindow,
        action: SnackBarAction(label: undoLabel, onPressed: onUndo),
      ),
    );
  }

  // 新提示顶掉旧的与排队中的，避免连点后积压一串横条
  void _replace(SnackBar bar) {
    clearSnackBars();
    removeCurrentSnackBar();
    showSnackBar(bar);
  }

  SnackBar _noticeBar(String text, {Duration? duration, SnackBarAction? action}) {
    return SnackBar(
      content: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () => removeCurrentSnackBar(),
        child: Text(text),
      ),
      width: noticeWidth,
      behavior: SnackBarBehavior.floating,
      duration: duration ?? noticeDuration(text),
      action: action,
    );
  }
}

void showNotice(BuildContext context, String text) {
  ScaffoldMessenger.maybeOf(context)?.showNotice(text);
}
