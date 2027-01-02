import 'package:material_ui/material_ui.dart';

import '../../../client/dto.dart';
import '../../common/widgets.dart';

class BotAvatarIconOption {
  const BotAvatarIconOption(this.id, this.label, this.icon);

  final String id;
  final String label;
  final IconData icon;
}

class BotAvatarColorOption {
  const BotAvatarColorOption(this.hex, this.label, this.color);

  final String hex;
  final String label;
  final Color color;
}

const defaultBotAvatarIcon = 'smart_toy';
const defaultBotAvatarGlyph = Icons.smart_toy_outlined;
const _avatarGlyphColor = Color(0xFFFFFFFF);

const botAvatarIcons = <BotAvatarIconOption>[
  BotAvatarIconOption(defaultBotAvatarIcon, '机器人', defaultBotAvatarGlyph),
  BotAvatarIconOption('code', '代码', Icons.code),
  BotAvatarIconOption('terminal', '终端', Icons.terminal),
  BotAvatarIconOption('bug_report', '调试', Icons.bug_report_outlined),
  BotAvatarIconOption('rocket', '火箭', Icons.rocket_launch_outlined),
  BotAvatarIconOption('science', '实验', Icons.science_outlined),
  BotAvatarIconOption('palette', '设计', Icons.palette_outlined),
  BotAvatarIconOption('book', '文档', Icons.menu_book_outlined),
  BotAvatarIconOption('globe', '网络', Icons.public_outlined),
  BotAvatarIconOption('database', '数据', Icons.storage_outlined),
  BotAvatarIconOption('psychology', '思考', Icons.psychology_outlined),
  BotAvatarIconOption('sparkles', '灵感', Icons.auto_awesome_outlined),
];

const botAvatarColors = <BotAvatarColorOption>[
  BotAvatarColorOption('#3b82f6', '蓝', Color(0xFF3B82F6)),
  BotAvatarColorOption('#6366f1', '靛蓝', Color(0xFF6366F1)),
  BotAvatarColorOption('#8b5cf6', '紫', Color(0xFF8B5CF6)),
  BotAvatarColorOption('#d946ef', '品红', Color(0xFFD946EF)),
  BotAvatarColorOption('#ec4899', '粉', Color(0xFFEC4899)),
  BotAvatarColorOption('#f43f5e', '玫红', Color(0xFFF43F5E)),
  BotAvatarColorOption('#f97316', '橙', Color(0xFFF97316)),
  BotAvatarColorOption('#f59e0b', '琥珀', Color(0xFFF59E0B)),
  BotAvatarColorOption('#22c55e', '绿', Color(0xFF22C55E)),
  BotAvatarColorOption('#14b8a6', '青', Color(0xFF14B8A6)),
];

IconData botAvatarGlyph(String? iconId) {
  for (final option in botAvatarIcons) {
    if (option.id == iconId) return option.icon;
  }
  return defaultBotAvatarGlyph;
}

// 未设置或不在预设内的色值返回 null，回落主题默认色
Color? botAvatarFill(String? hex) {
  if (hex == null) return null;
  final normalized = hex.toLowerCase();
  for (final option in botAvatarColors) {
    if (option.hex == normalized) return option.color;
  }
  return null;
}

/// 机器人头像：预设图标 + 颜色圆形徽标，可挂运行中/待确认状态点
class BotAvatar extends StatelessWidget {
  const BotAvatar({this.iconId, this.colorHex, this.size = 40, this.tone, super.key});

  BotAvatar.forBot(WorkspaceRecord bot, {double size = 40, StatusTone? tone, Key? key})
    : this(iconId: bot.avatarIcon, colorHex: bot.avatarColor, size: size, tone: tone, key: key);

  final String? iconId;
  final String? colorHex;
  final double size;
  final StatusTone? tone;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final fill = botAvatarFill(colorHex);
    final avatar = Container(
      width: size,
      height: size,
      decoration: BoxDecoration(color: fill ?? scheme.primaryContainer, shape: BoxShape.circle),
      child: Icon(
        botAvatarGlyph(iconId),
        size: size * 0.5,
        color: fill == null ? scheme.onPrimaryContainer : _avatarGlyphColor,
      ),
    );
    final tone = this.tone;
    if (tone == null) return avatar;
    return SizedBox(
      width: size,
      height: size,
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          avatar,
          Positioned(
            right: -1,
            bottom: -1,
            child: Container(
              padding: const EdgeInsets.all(2),
              decoration: BoxDecoration(color: scheme.surfaceContainerLowest, shape: BoxShape.circle),
              child: StatusDot.tone(tone),
            ),
          ),
        ],
      ),
    );
  }
}
