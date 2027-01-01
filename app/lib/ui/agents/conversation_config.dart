import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../client/dto.dart';
import '../../state/app_state.dart';
import '../common/guard.dart';
import 'capsules.dart';
import 'effort_picker.dart';
import 'mode_picker.dart';
import 'model_picker.dart';

/// 对话级配置的三条选择流程（头部胶囊 / 详情面板 / 输入区胶囊共用）。
/// 弹层返回值三态：null = 取消、'' = 恢复默认、其余 = 值；与当前值相同不下发；服务端杀进程惰性重建，下条消息生效
Future<void> pickConversationModel(
  BuildContext context,
  WidgetRef ref,
  ConversationRecord conversation,
  CatalogItem agent,
  Rect anchor,
) async {
  final selection = await showModelPicker(context, anchor: anchor, agent: agent, current: conversation.model);
  if (!context.mounted) return;
  await _configure(context, selection, conversation.model, (value) {
    return ref.read(appStateProvider.notifier).configureConversation(conversation.id, model: value);
  });
}

Future<void> pickConversationMode(
  BuildContext context,
  WidgetRef ref,
  ConversationRecord conversation,
  CatalogItem agent,
  Rect anchor,
) async {
  final selection = await showModePicker(context, anchor: anchor, agent: agent, current: conversation.permissionMode);
  if (!context.mounted) return;
  await _configure(context, selection, conversation.permissionMode, (value) {
    return ref.read(appStateProvider.notifier).configureConversation(conversation.id, permissionMode: value);
  });
}

Future<void> pickConversationEffort(
  BuildContext context,
  WidgetRef ref,
  ConversationRecord conversation,
  CatalogItem agent,
  Rect anchor,
) async {
  final selection = await showEffortPicker(
    context,
    anchor: anchor,
    agent: agent,
    current: conversation.effort,
    subtitle: effectiveModel(conversation, agent),
  );
  if (!context.mounted) return;
  await _configure(context, selection, conversation.effort, (value) {
    return ref.read(appStateProvider.notifier).configureConversation(conversation.id, effort: value);
  });
}

Future<void> _configure(
  BuildContext context,
  String? selection,
  String? current,
  Future<void> Function(String value) configure,
) async {
  if (selection == null || selection == (current ?? '')) return;
  await guardApi(context, () => configure(selection));
}
