import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../client/api.dart';
import '../../client/dto.dart';
import '../../state/app_state.dart';
import '../common/guard.dart';
import 'dialogs.dart';
import 'list_groups.dart';

// 会话列表与对话页共用：弹窗确认 → API → 收尾回调
Future<void> renameConversationFlow(BuildContext context, WidgetRef ref, ConversationRecord conversation) async {
  final title = await showRenameDialog(context, conversation.title);
  if (title == null || title.isEmpty || title == conversation.title) return;
  if (!context.mounted) return;
  await guardApi(context, () => ref.read(appStateProvider.notifier).renameConversation(conversation.id, title));
}

// 删除是软删：SnackBar 给一段撤销窗，撤销后经 onRestored 让页面重新选中
Future<void> deleteConversationFlow(
  BuildContext context,
  WidgetRef ref,
  ConversationRecord conversation, {
  required VoidCallback onDeleted,
  VoidCallback? onRestored,
}) async {
  final confirmed = await confirmDeleteConversation(context, conversation);
  if (!confirmed || !context.mounted) return;
  // 撤销回调跑在 SnackBar 里，届时原 widget 可能已卸载：容器与 messenger 先在这里抓住
  final container = ProviderScope.containerOf(context, listen: false);
  final messenger = ScaffoldMessenger.of(context);
  await guardApi(context, () async {
    await ref.read(appStateProvider.notifier).deleteConversation(conversation.id);
    onDeleted();
    messenger.showSnackBar(
      SnackBar(
        content: Text('已删除「${conversationTitle(conversation)}」'),
        duration: const Duration(seconds: 5),
        action: SnackBarAction(
          label: '撤销',
          onPressed: () async {
            try {
              await container.read(appStateProvider.notifier).restoreConversation(conversation.id);
              onRestored?.call();
            } on ApiException catch (error) {
              messenger.showSnackBar(SnackBar(content: Text(error.message)));
            }
          },
        ),
      ),
    );
  });
}
