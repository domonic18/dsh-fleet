import 'package:material_ui/material_ui.dart';

import '../../client/dto.dart';
import 'mode_sheet.dart' show dangerousModes;

// 胶囊显示 prompt 时真正生效的值：对话自身配置 → Agent 默认 → CLI 默认
String effectiveModel(ConversationRecord conversation, CatalogItem agent) =>
    conversation.model ?? agent.defaultModel ?? '默认模型';

String effectivePermissionMode(ConversationRecord conversation, CatalogItem agent) =>
    conversation.permissionMode ?? agent.defaultPermissionMode ?? '默认权限';

// 输入区上方的模型/权限胶囊：ACP 驱动不消费 model 不显示模型胶囊
// 模型已并入对话头部胶囊，输入区只留权限胶囊时传 showModel: false
class AgentCapsules extends StatelessWidget {
  const AgentCapsules({
    required this.conversation,
    required this.agent,
    required this.running,
    required this.onModel,
    required this.onMode,
    this.showModel = true,
    this.showPermission = true,
    super.key,
  });

  final ConversationRecord conversation;
  final CatalogItem agent;
  final bool running;
  final VoidCallback onModel;
  final VoidCallback onMode;
  final bool showModel;
  final bool showPermission;

  @override
  Widget build(BuildContext context) {
    final showModel = this.showModel && conversation.kind != acpKind;
    final showMode = showPermission && agent.permissionModes.isNotEmpty;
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
    final scheme = Theme.of(context).colorScheme;
    final foreground = dangerous ? scheme.error : scheme.onSurface;
    final soft = dangerous ? scheme.error : scheme.onSurfaceVariant;
    final shape = const StadiumBorder();
    return Opacity(
      opacity: onPressed == null ? 0.55 : 1,
      child: Material(
        color: scheme.surfaceContainerHigh,
        shape: shape,
        child: InkWell(
          customBorder: shape,
          onTap: onPressed,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(10, 5, 8, 5),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(icon, size: 14, color: soft),
                const SizedBox(width: 6),
                Flexible(child: Text(label, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12, color: foreground))),
                const SizedBox(width: 2),
                Icon(Icons.chevron_right_rounded, size: 14, color: soft),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
