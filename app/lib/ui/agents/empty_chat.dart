import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../client/dto.dart';
import 'list/bot_actions.dart';
import 'list/bot_avatar.dart';

// 机器人还没有对话时的空态：名称 + 新建对话 + 机器人操作菜单
class EmptyChat extends ConsumerWidget {
  const EmptyChat({required this.workspace, required this.onCreate, super.key});

  final WorkspaceRecord workspace;
  final VoidCallback onCreate;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          BotAvatar.forBot(workspace, size: 64),
          const SizedBox(height: 12),
          Text(workspace.name, style: theme.textTheme.titleMedium?.copyWith(fontSize: 16, fontWeight: FontWeight.w600)),
          const SizedBox(height: 4),
          Text('还没有对话', style: theme.textTheme.bodySmall?.copyWith(color: scheme.onSurfaceVariant)),
          const SizedBox(height: 16),
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              FilledButton.icon(
                onPressed: onCreate,
                icon: const Icon(Icons.add_rounded, size: 18),
                label: const Text('新建对话'),
              ),
              const SizedBox(width: 8),
              PopupMenuButton<String>(
                tooltip: '机器人操作',
                padding: EdgeInsets.zero,
                onSelected: (action) => handleBotAction(context, ref, workspace, action),
                itemBuilder: (context) => botActionMenuItems(workspace),
                child: Container(
                  height: 40,
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(20),
                    border: Border.all(color: scheme.outlineVariant),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(Icons.more_horiz_rounded, size: 18, color: scheme.onSurface),
                      const SizedBox(width: 6),
                      Text(
                        '机器人操作',
                        style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600, color: scheme.onSurface),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
