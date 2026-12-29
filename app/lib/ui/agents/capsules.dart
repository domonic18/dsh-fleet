import 'package:material_ui/material_ui.dart';

import '../../client/dto.dart';
import '../common/anchored_menu.dart';
import 'mode_picker.dart' show dangerousModes;
import 'model_labels.dart';

// 输入区显示 prompt 时真正生效的值：CLI 实际报告的模型 → 对话自身配置 → Agent 默认 → CLI 默认
String effectiveModel(ConversationRecord conversation, CatalogItem? agent) {
  for (final candidate in [conversation.resolvedModel, conversation.model, agent?.defaultModel]) {
    if (candidate == null || candidate.isEmpty || isDefaultModelAlias(candidate)) continue;
    return modelDisplayName(candidate);
  }
  return '默认模型';
}

String effectivePermissionMode(ConversationRecord conversation, CatalogItem agent) =>
    conversation.permissionMode ?? agent.defaultPermissionMode ?? '默认权限';

bool effectivePermissionDangerous(ConversationRecord conversation, CatalogItem agent) =>
    dangerousModes.contains(conversation.permissionMode ?? agent.defaultPermissionMode);

/// 输入框底行左侧的权限模式文字按钮：无底色，点击在按钮处弹出锚定选择菜单（回调带锚点矩形）
class PermissionComposerButton extends StatelessWidget {
  const PermissionComposerButton({required this.label, required this.onPressed, this.dangerous = false, super.key});

  final String label;
  final void Function(Rect anchor)? onPressed;
  final bool dangerous;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final color = dangerous ? scheme.error : scheme.onSurfaceVariant;
    return Opacity(
      opacity: onPressed == null ? 0.55 : 1,
      child: Material(
        type: MaterialType.transparency,
        child: InkWell(
          customBorder: const StadiumBorder(),
          onTap: onPressed == null
              ? null
              : () {
                  final anchor = anchorRect(context);
                  if (anchor != null) onPressed!(anchor);
                },
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 6),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(dangerous ? Icons.warning_amber_rounded : Icons.shield_outlined, size: 15, color: color),
                const SizedBox(width: 5),
                Flexible(child: Text(label, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12.5, color: color))),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// 输入框底行右侧的模型 + 思考深度胶囊（仿 Codex）：模型名浅色 + 思考深度强调色，点击弹出思考深度滑杆
class ModelEffortPill extends StatelessWidget {
  const ModelEffortPill({required this.model, required this.effort, required this.onPressed, super.key});

  final String model;
  final String effort;
  final void Function(Rect anchor)? onPressed;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final shape = const StadiumBorder();
    return Opacity(
      opacity: onPressed == null ? 0.55 : 1,
      child: Material(
        color: scheme.surfaceContainerHighest,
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
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Flexible(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 160),
                    child: Text(
                      model,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 12.5, color: scheme.onSurface),
                    ),
                  ),
                ),
                const SizedBox(width: 6),
                Text(effort, style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, color: scheme.primary)),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
