import 'package:material_ui/material_ui.dart';

/// 推入页顶部浮动圆形返回按钮（dsh-Go AppPage 风格）
class PageBackButton extends StatelessWidget {
  const PageBackButton({required this.onTap, this.tooltip = '返回', super.key});

  final VoidCallback onTap;
  final String tooltip;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return IconButton(
      tooltip: tooltip,
      onPressed: onTap,
      icon: const Icon(Icons.arrow_back_rounded, size: 20),
      style: IconButton.styleFrom(
        backgroundColor: scheme.surfaceContainerHigh,
        foregroundColor: scheme.onSurface,
        shape: CircleBorder(side: BorderSide(color: scheme.outlineVariant)),
        fixedSize: const Size(40, 40),
        padding: EdgeInsets.zero,
      ),
    );
  }
}

/// 推入页骨架（dsh-Go AppPage 风格）：内容铺满 + 左上角浮动返回键
class PushedPage extends StatelessWidget {
  const PushedPage({required this.child, super.key});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Stack(
        children: [
          Positioned.fill(child: child),
          Positioned(
            top: 12,
            left: 16,
            child: SafeArea(child: PageBackButton(onTap: () => Navigator.of(context).maybePop())),
          ),
        ],
      ),
    );
  }
}

/// 推入页头部的品牌标底砖（dsh-Go 72 圆角方砖）
class HeroTile extends StatelessWidget {
  const HeroTile({required this.child, super.key});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 72,
      height: 72,
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.surfaceContainerHigh,
        borderRadius: BorderRadius.circular(18),
      ),
      child: Center(child: child),
    );
  }
}

/// 推入页头部（dsh-Go PageHero）：品牌标 + 标题 + 副标题 + 右侧操作
class PageHero extends StatelessWidget {
  const PageHero({required this.leading, required this.title, this.subtitle, this.trailing, super.key});

  final Widget leading;
  final String title;
  final Widget? subtitle;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(0, 4, 0, 20),
      child: Row(
        children: [
          leading,
          const SizedBox(width: 16),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  title,
                  style: theme.textTheme.headlineSmall?.copyWith(
                    fontSize: 22,
                    fontWeight: FontWeight.w600,
                    height: 1.3,
                  ),
                  overflow: TextOverflow.ellipsis,
                ),
                if (subtitle != null) Padding(padding: const EdgeInsets.only(top: 4), child: subtitle!),
              ],
            ),
          ),
          if (trailing != null) Padding(padding: const EdgeInsets.only(left: 12), child: trailing!),
        ],
      ),
    );
  }
}
