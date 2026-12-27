import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../client/dto.dart';
import '../../state/app_state.dart';
import '../common/guard.dart';
import 'dialogs.dart';

// 会话列表与对话页共用：弹窗确认 → API → 收尾回调
Future<void> renameConversationFlow(BuildContext context, WidgetRef ref, ConversationRecord conversation) async {
  final title = await showRenameDialog(context, conversation.title);
  if (title == null || title.isEmpty || title == conversation.title) return;
  if (!context.mounted) return;
  await guardApi(context, () => ref.read(appStateProvider.notifier).renameConversation(conversation.id, title));
}

Future<void> deleteConversationFlow(
  BuildContext context,
  WidgetRef ref,
  ConversationRecord conversation, {
  required VoidCallback onDeleted,
}) async {
  final confirmed = await confirmDeleteConversation(context, conversation);
  if (!confirmed || !context.mounted) return;
  await guardApi(context, () async {
    await ref.read(appStateProvider.notifier).deleteConversation(conversation.id);
    onDeleted();
  });
}
