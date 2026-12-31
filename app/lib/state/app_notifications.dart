import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../client/dto.dart';
import '../client/notifications.dart';
import 'prefs.dart';

class TransitionNotice {
  const TransitionNotice({required this.title, required this.body});

  final String title;
  final String body;
}

String _conversationTitle(ConversationRecord record) => record.title.isEmpty ? '新对话' : record.title;

// 两次状态快照之间的推送：回合 running→非 running（完成/出错）、待审批数增加（复用 state.pendingRequests）
List<TransitionNotice> notifyTransitions(AgentsState before, AgentsState after) {
  final previous = {for (final conversation in before.conversations) conversation.id: conversation};
  final notices = <TransitionNotice>[];
  for (final conversation in after.conversations) {
    final old = previous[conversation.id];
    if (old == null) continue;
    final title = _conversationTitle(conversation);
    if (old.status == ConversationStatus.running && conversation.status != ConversationStatus.running) {
      notices.add(
        TransitionNotice(title: title, body: conversation.status == ConversationStatus.error ? '回合出错' : '回合完成'),
      );
      continue;
    }
    final beforePending = before.pendingRequests[conversation.id] ?? 0;
    final afterPending = after.pendingRequests[conversation.id] ?? 0;
    if (afterPending > beforePending) {
      notices.add(TransitionNotice(title: title, body: afterPending == 1 ? '等待审批或回复' : '有 $afterPending 条待审批'));
    }
  }
  return notices;
}

// 只弹系统通知的三道闸：用户开了开关 ∧ 页面在后台 ∧ 浏览器已授权
class NotificationsGateway {
  NotificationsGateway({
    required this.enabled,
    this.hidden = pageHidden,
    this.permission = notificationPermission,
    this.show = showNotification,
  });

  final bool Function() enabled;
  final bool Function() hidden;
  final String Function() permission;
  final void Function(String title, String body) show;

  void deliver(TransitionNotice notice) {
    if (!enabled() || !hidden() || permission() != 'granted') return;
    show(notice.title, notice.body);
  }
}

final appNotificationsProvider = Provider<NotificationsGateway>(
  (ref) => NotificationsGateway(enabled: () => ref.read(prefsProvider).notifyEnabled),
);

class NotificationPermissionController extends Notifier<String> {
  @override
  String build() => notificationPermission();

  void refresh() => state = notificationPermission();

  Future<bool> request() async {
    final result = await requestNotificationPermission();
    state = result;
    return result == 'granted';
  }
}

final notificationPermissionProvider = NotifierProvider<NotificationPermissionController, String>(
  NotificationPermissionController.new,
);
