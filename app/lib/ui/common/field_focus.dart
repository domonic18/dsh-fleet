import 'package:flutter/scheduler.dart';
import 'package:flutter/widgets.dart';

/// 让「框架认为有焦点、引擎却没有编辑会话」的输入框重新接上编辑会话（成因见 client/browser_text_focus_web.dart）：
/// 先失焦、下一帧再聚焦。引擎要先后收到「未聚焦」「已聚焦」两次语义更新才会重新激活输入框，两步落在同一帧等于没做
void resyncFieldFocus(FocusNode node) {
  if (!node.hasFocus) return;
  node.unfocus();
  SchedulerBinding.instance
    ..addPostFrameCallback((_) {
      if (node.canRequestFocus) node.requestFocus();
    })
    ..scheduleFrame();
}
