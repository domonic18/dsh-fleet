import 'package:material_ui/material_ui.dart';

import 'bot_avatar.dart';

class BotAvatarSelection {
  const BotAvatarSelection({this.iconId, this.colorHex});

  // null = 默认（smart_toy / 主题色）
  final String? iconId;
  final String? colorHex;
}

Future<BotAvatarSelection?> showBotAvatarPickerDialog(BuildContext context, {String? iconId, String? colorHex}) {
  return showDialog<BotAvatarSelection>(
    context: context,
    builder: (context) => _BotAvatarPickerDialog(iconId: iconId, colorHex: colorHex),
  );
}

/// 颜色 + 图标选择区，创建机器人对话框与更换头像对话框共用
class BotAvatarPicker extends StatelessWidget {
  const BotAvatarPicker({
    required this.iconId,
    required this.colorHex,
    required this.onIconChanged,
    required this.onColorChanged,
    super.key,
  });

  final String? iconId;
  final String? colorHex;
  final ValueChanged<String?> onIconChanged;
  final ValueChanged<String?> onColorChanged;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final fill = botAvatarFill(colorHex);
    final normalized = colorHex?.toLowerCase();
    var knownIcon = false;
    for (final option in botAvatarIcons) {
      if (option.id == iconId) knownIcon = true;
    }
    final selectedIcon = knownIcon ? iconId : defaultBotAvatarIcon;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Row(
          children: [
            _ColorSwatch(
              key: const ValueKey('bot-avatar-color-default'),
              color: scheme.primaryContainer,
              iconColor: scheme.onPrimaryContainer,
              label: '默认颜色',
              selected: fill == null,
              onTap: () => onColorChanged(null),
            ),
            for (final option in botAvatarColors) ...[
              const SizedBox(width: 6),
              _ColorSwatch(
                key: ValueKey('bot-avatar-color-${option.hex}'),
                color: option.color,
                iconColor: const Color(0xFFFFFFFF),
                label: option.label,
                selected: fill != null && normalized == option.hex,
                onTap: () => onColorChanged(option.hex),
              ),
            ],
          ],
        ),
        const SizedBox(height: 10),
        Row(
          children: [
            for (final (index, option) in botAvatarIcons.indexed) ...[
              if (index > 0) const SizedBox(width: 4),
              _IconChoice(
                key: ValueKey('bot-avatar-icon-${option.id}'),
                option: option,
                selected: selectedIcon == option.id,
                onTap: () => onIconChanged(option.id == defaultBotAvatarIcon ? null : option.id),
              ),
            ],
          ],
        ),
      ],
    );
  }
}

class _ColorSwatch extends StatelessWidget {
  const _ColorSwatch({
    required this.color,
    required this.iconColor,
    required this.label,
    required this.selected,
    required this.onTap,
    super.key,
  });

  final Color color;
  final Color iconColor;
  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Tooltip(
      message: label,
      child: Semantics(
        button: true,
        selected: selected,
        label: label,
        excludeSemantics: true,
        child: InkWell(
          customBorder: const CircleBorder(),
          onTap: onTap,
          child: Container(
            width: 28,
            height: 28,
            padding: const EdgeInsets.all(2),
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              border: Border.all(color: selected ? scheme.primary : scheme.outlineVariant, width: selected ? 2 : 1),
            ),
            child: DecoratedBox(
              decoration: BoxDecoration(color: color, shape: BoxShape.circle),
              child: selected ? Icon(Icons.check, size: 14, color: iconColor) : null,
            ),
          ),
        ),
      ),
    );
  }
}

class _IconChoice extends StatelessWidget {
  const _IconChoice({required this.option, required this.selected, required this.onTap, super.key});

  final BotAvatarIconOption option;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Tooltip(
      message: option.label,
      child: Semantics(
        button: true,
        selected: selected,
        label: option.label,
        excludeSemantics: true,
        child: Material(
          color: selected
              ? scheme.primary.withValues(alpha: 0.18)
              : scheme.surfaceContainerHighest.withValues(alpha: 0.6),
          borderRadius: BorderRadius.circular(10),
          child: InkWell(
            borderRadius: BorderRadius.circular(10),
            onTap: onTap,
            child: SizedBox(
              width: 34,
              height: 34,
              child: Icon(option.icon, size: 18, color: selected ? scheme.primary : scheme.onSurfaceVariant),
            ),
          ),
        ),
      ),
    );
  }
}

class _BotAvatarPickerDialog extends StatefulWidget {
  const _BotAvatarPickerDialog({this.iconId, this.colorHex});

  final String? iconId;
  final String? colorHex;

  @override
  State<_BotAvatarPickerDialog> createState() => _BotAvatarPickerDialogState();
}

class _BotAvatarPickerDialogState extends State<_BotAvatarPickerDialog> {
  late String? _iconId = widget.iconId == defaultBotAvatarIcon ? null : widget.iconId;
  late String? _colorHex = widget.colorHex;

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('机器人头像'),
      content: SizedBox(
        width: 480,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            BotAvatar(iconId: _iconId, colorHex: _colorHex, size: 56),
            const SizedBox(height: 14),
            BotAvatarPicker(
              iconId: _iconId,
              colorHex: _colorHex,
              onIconChanged: (value) => setState(() => _iconId = value),
              onColorChanged: (value) => setState(() => _colorHex = value),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('取消')),
        FilledButton(
          onPressed: () => Navigator.of(context).pop(BotAvatarSelection(iconId: _iconId, colorHex: _colorHex)),
          child: const Text('保存'),
        ),
      ],
    );
  }
}
