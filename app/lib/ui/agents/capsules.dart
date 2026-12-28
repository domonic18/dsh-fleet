import 'package:material_ui/material_ui.dart';

import '../../client/dto.dart';
import 'mode_sheet.dart' show dangerousModes;

// 胶囊显示 prompt 时真正生效的值：对话自身配置 → Agent 默认 → CLI 默认
String effectiveModel(ConversationRecord conversation, CatalogItem agent) =>
    conversation.model ?? agent.defaultModel ?? '默认模型';

String effectivePermissionMode(ConversationRecord conversation, CatalogItem agent) =>
    conversation.permissionMode ?? agent.defaultPermissionMode ?? '默认权限';

// 输入区上方的模型/权限胶囊：ACP 驱动不消费 model 不显示模型胶囊
class AgentCapsules extends StatelessWidget {
  const AgentCapsules({
    required this.conversation,
    required this.agent,
    required this.running,
    required this.onModel,
    required this.onMode,
    super.key,
  });

  final ConversationRecord conversation;
  final CatalogItem agent;
  final bool running;
  final VoidCallback onModel;
  final VoidCallback onMode;

  @override
  Widget build(BuildContext context) {
    final showModel = conversation.kind != acpKind;
    final showMode = agent.permissionModes.isNotEmpty;
    if (!showModel && !showMode) return const SizedBox.shrink();
    return Row(
      children: [
        if (showModel)
          Flexible(
            child: _Capsule(
              icon: Icons.memory_outlined,
              label: effectiveModel(conversation, agent),
              onPressed: running ? null : onModel,
            ),
          ),
        if (showModel && showMode) const SizedBox(width: 8),
        if (showMode)
          Flexible(
            child: _Capsule(
              icon: Icons.shield_outlined,
              label: effectivePermissionMode(conversation, agent),
              onPressed: running ? null : onMode,
              dangerous: dangerousModes.contains(conversation.permissionMode ?? agent.defaultPermissionMode),
            ),
          ),
      ],
    );
  }
}

class _Capsule extends StatelessWidget {
  const _Capsule({required this.icon, required this.label, required this.onPressed, this.dangerous = false});

  final IconData icon;
  final String label;
  final VoidCallback? onPressed;
  final bool dangerous;

  @override
  Widget build(BuildContext context) {
    final error = Theme.of(context).colorScheme.error;
    return OutlinedButton.icon(
      onPressed: onPressed,
      style: OutlinedButton.styleFrom(
        minimumSize: const Size(0, 28),
        padding: const EdgeInsets.symmetric(horizontal: 10),
        textStyle: const TextStyle(fontSize: 12),
        foregroundColor: dangerous ? error : null,
        side: BorderSide(color: dangerous ? error : Colors.grey),
        shape: const StadiumBorder(),
      ),
      icon: Icon(icon, size: 14),
      label: Text(label, overflow: TextOverflow.ellipsis),
    );
  }
}
