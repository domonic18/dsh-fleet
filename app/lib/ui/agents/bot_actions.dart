import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../client/dto.dart';
import '../../state/app_state.dart';
import '../common/guard.dart';
import 'bot_avatar_picker.dart';
import 'bot_memory_page.dart';
import 'dialogs.dart';

Future<void> renameBotFlow(BuildContext context, WidgetRef ref, WorkspaceRecord bot) async {
  final name = await showRenameDialog(context, bot.name, title: '重命名机器人');
  if (name == null || name.isEmpty || name == bot.name) return;
  if (!context.mounted) return;
  await guardApi(context, () => ref.read(appStateProvider.notifier).updateWorkspace(bot.id, name: name));
}

Future<void> changeBotAvatarFlow(BuildContext context, WidgetRef ref, WorkspaceRecord bot) async {
  final selection = await showBotAvatarPickerDialog(context, iconId: bot.avatarIcon, colorHex: bot.avatarColor);
  if (selection == null || !context.mounted) return;
  await guardApi(
    context,
    () => ref.read(appStateProvider.notifier).updateWorkspace(
      bot.id,
      avatarIcon: selection.iconId ?? '',
      avatarColor: selection.colorHex ?? '',
    ),
  );
}

Future<void> togglePinBotFlow(BuildContext context, WidgetRef ref, WorkspaceRecord bot) async {
  await guardApi(context, () => ref.read(appStateProvider.notifier).updateWorkspace(bot.id, pinned: bot.pinned != true));
}

Future<void> removeBotFlow(BuildContext context, WidgetRef ref, WorkspaceRecord bot) async {
  final confirmed = await confirmRemoveBot(context, bot);
  if (!confirmed || !context.mounted) return;
  await guardApi(context, () => ref.read(appStateProvider.notifier).removeWorkspace(bot.id));
}

Future<void> handleBotAction(BuildContext context, WidgetRef ref, WorkspaceRecord bot, String action) async {
  if (action == 'avatar') {
    await changeBotAvatarFlow(context, ref, bot);
    return;
  }
  if (action == 'rename') {
    await renameBotFlow(context, ref, bot);
    return;
  }
  if (action == 'pin') {
    await togglePinBotFlow(context, ref, bot);
    return;
  }
  if (action == 'memory') {
    Navigator.of(context).push(BotMemoryPage.route(bot));
    return;
  }
  if (action == 'remove') await removeBotFlow(context, ref, bot);
}

List<PopupMenuEntry<String>> botActionMenuItems(WorkspaceRecord bot) => [
  const PopupMenuItem(value: 'avatar', child: Text('更换头像')),
  const PopupMenuItem(value: 'rename', child: Text('重命名机器人')),
  PopupMenuItem(value: 'pin', child: Text(bot.pinned == true ? '取消置顶' : '置顶')),
  const PopupMenuItem(value: 'memory', child: Text('记忆')),
  const PopupMenuItem(value: 'remove', child: Text('移除机器人')),
];
