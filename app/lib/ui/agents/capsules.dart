import 'package:material_ui/material_ui.dart';

import '../../client/dto.dart';
import '../common/anchored_menu.dart';
import 'mode_picker.dart' show dangerousModes;
import 'model_labels.dart';

// 胶囊显示 prompt 时真正生效的值：CLI 实际报告的模型 → 对话自身配置 → Agent 默认 → CLI 默认
String effectiveModel(ConversationRecord conversation, CatalogItem? agent) {
  for (final candidate in [conversation.resolvedModel, conversation.model, agent?.defaultModel]) {
    if (candidate == null || candidate.isEmpty || isDefaultModelAlias(candidate)) continue;
    return modelDisplayName(candidate);
  }
  return '默认模型';
}

String effectivePermissionMode(ConversationRecord conversation, CatalogItem agent) =>
    conversation.permissionMode ?? agent.defaultPermissionMode ?? '默认权限';

// 模型/权限胶囊：点击在胶囊下方弹出锚定选择菜单（回调带胶囊锚点矩形）
// 模型已并入对话头部胶囊，输入区只留权限胶囊时传 showModel: false；ACP 驱动不消费 model 不显示模型胶囊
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
  final void Function(Rect anchor) onModel;
  final void Function(Rect anchor) onMode;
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
            child: SessionCapsule(
              icon: Icons.memory_outlined,
              label: effectiveModel(conversation, agent),
              onPressed: running ? null : onModel,
            ),
          ),
        if (showModel && showMode) const SizedBox(width: 8),
        if (showMode)
          Flexible(
            child: SessionCapsule(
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

/// 输入区胶囊：点击在胶囊下方弹出锚定选择菜单（回调带胶囊锚点矩形）
class SessionCapsule extends StatelessWidget {
  const SessionCapsule({required this.icon, required this.label, required this.onPressed, this.dangerous = false, super.key});

  final IconData icon;
  final String label;
  final void Function(Rect anchor)? onPressed;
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
          onTap: onPressed == null
              ? null
              : () {
                  final anchor = anchorRect(context);
                  if (anchor != null) onPressed!(anchor);
                },
          child: Padding(
            padding: const EdgeInsets.fromLTRB(10, 5, 8, 5),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(icon, size: 14, color: soft),
                const SizedBox(width: 6),
                Flexible(child: Text(label, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12, color: foreground))),
                const SizedBox(width: 2),
                Icon(Icons.expand_more_rounded, size: 14, color: soft),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
