import 'package:flutter_svg/flutter_svg.dart';
import 'package:material_ui/material_ui.dart';

// 品牌 SVG 来自 Simple Icons（CC0 1.0），商标归各自持有者；claude/deepseek/gemini 保留品牌色，openai/opencode 是单色标，染成主题前景色
const _brandMonoAssets = {'assets/brands/openai.svg', 'assets/brands/opencode.svg'};

String? agentBrandAsset(String agentId, String kind) {
  final id = agentId.toLowerCase();
  if (id.startsWith('claude') || kind == 'claude-code') return 'assets/brands/claude.svg';
  if (id.startsWith('codex') || kind == 'codex') return 'assets/brands/openai.svg';
  if (id.contains('gemini')) return 'assets/brands/googlegemini.svg';
  if (id.contains('opencode')) return 'assets/brands/opencode.svg';
  if (id.startsWith('dsh') || id.startsWith('deepseek') || kind == 'dsh') return 'assets/brands/deepseek.svg';
  return null;
}

IconData agentFallbackIcon(String agentId, String kind) {
  final id = agentId.toLowerCase();
  if (id.startsWith('workbuddy') || kind == 'workbuddy') return Icons.handyman_outlined;
  if (kind == 'acp') return Icons.extension_outlined;
  return Icons.smart_toy_outlined;
}

class AgentIcon extends StatelessWidget {
  const AgentIcon({super.key, required this.agentId, required this.kind, this.size = 18, this.running = false});

  const AgentIcon.dsh({super.key, this.size = 18, this.running = false}) : agentId = 'dsh', kind = 'dsh';

  final String agentId;
  final String kind;
  final double size;
  final bool running;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final asset = agentBrandAsset(agentId, kind);
    final Widget glyph = asset == null
        ? Icon(agentFallbackIcon(agentId, kind), size: size, color: scheme.onSurfaceVariant)
        : SvgPicture.asset(
            asset,
            width: size,
            height: size,
            colorFilter: _brandMonoAssets.contains(asset) ? ColorFilter.mode(scheme.onSurface, BlendMode.srcIn) : null,
          );
    if (!running) return glyph;
    return Semantics(
      label: '运行中',
      child: _BreathingIcon(child: glyph),
    );
  }
}

// 运行中动效：只让图标透明度往复，不改布局尺寸（列表行不抖）
class _BreathingIcon extends StatefulWidget {
  const _BreathingIcon({required this.child});

  final Widget child;

  @override
  State<_BreathingIcon> createState() => _BreathingIconState();
}

class _BreathingIconState extends State<_BreathingIcon> with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 900),
  )..repeat(reverse: true);
  late final Animation<double> _opacity = Tween<double>(
    begin: 0.35,
    end: 1,
  ).animate(CurvedAnimation(parent: _controller, curve: Curves.easeInOut));

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => FadeTransition(opacity: _opacity, child: widget.child);
}
