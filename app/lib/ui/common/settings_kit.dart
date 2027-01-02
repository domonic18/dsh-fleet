import 'package:material_ui/material_ui.dart';

import 'anchored_menu.dart';

const double settingsContentMaxWidth = 720;

/// 设置分区里分组卡之间的间距（设置页各分区与推入页共用）
const double settingsSectionGap = 24;

/// 设置分区页外框：居中限宽滚动列 + 大字标题（dsh-Go AppPage 大标题风格）
class SettingsPageBody extends StatelessWidget {
  const SettingsPageBody({required this.title, this.subtitle, required this.children, super.key});

  final String title;
  final String? subtitle;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    return Align(
      alignment: Alignment.topCenter,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: settingsContentMaxWidth),
        child: ListView(
          padding: const EdgeInsets.fromLTRB(24, 20, 24, 40),
          children: [
            PageHeading(title, subtitle: subtitle),
            const SizedBox(height: 22),
            ...children,
          ],
        ),
      ),
    );
  }
}

class PageHeading extends StatelessWidget {
  const PageHeading(this.title, {this.subtitle, super.key});

  final String title;
  final String? subtitle;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          title,
          style: theme.textTheme.headlineSmall?.copyWith(fontSize: 22, fontWeight: FontWeight.w600, height: 1.3),
        ),
        if (subtitle != null)
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Text(
              subtitle!,
              style: theme.textTheme.bodySmall?.copyWith(fontSize: 12.5, color: scheme.onSurfaceVariant, height: 1.5),
            ),
          ),
      ],
    );
  }
}

/// 分组标题：小号加粗 tertiary 文本（dsh-Go SettingsSection 标题）
class SettingsGroupTitle extends StatelessWidget {
  const SettingsGroupTitle(this.label, {this.trailing, super.key});

  final String label;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.fromLTRB(8, 0, 8, 8),
      child: Row(
        children: [
          Expanded(
            child: Text(
              label,
              style: TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w600,
                letterSpacing: 0.3,
                color: scheme.onSurfaceVariant,
              ),
            ),
          ),
          ?trailing,
        ],
      ),
    );
  }
}

/// 分组卡片：大圆角低对比底 + 无分隔线（行间 2px 留白）；可带卡下脚注
class SettingsGroupCard extends StatelessWidget {
  const SettingsGroupCard({required this.children, this.footnote, super.key});

  final List<Widget> children;
  final String? footnote;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        Material(
          color: scheme.surfaceContainerLow,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(20),
            side: BorderSide(color: scheme.outlineVariant.withValues(alpha: 0.7)),
          ),
          clipBehavior: Clip.antiAlias,
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 4),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                for (final (index, child) in children.indexed) ...[if (index > 0) const SizedBox(height: 2), child],
              ],
            ),
          ),
        ),
        if (footnote != null)
          Padding(
            padding: const EdgeInsets.fromLTRB(8, 8, 8, 0),
            child: Text(footnote!, style: TextStyle(fontSize: 12, height: 1.45, color: scheme.onSurfaceVariant)),
          ),
      ],
    );
  }
}

/// 设置行（dsh-Go ListPageRow）：20px 线条图标 + 15px 标题 + 12px 副标题 + 右侧值 + chevron；
/// onTapAnchor 版本点击回传本行 Overlay 矩形供锚定菜单定位
class SettingsRow extends StatelessWidget {
  const SettingsRow({
    required this.title,
    this.icon,
    this.leading,
    this.subtitle,
    this.subtitleWidget,
    this.subtitleColor,
    this.value,
    this.trailing,
    this.onTap,
    this.onTapAnchor,
    this.destructive = false,
    this.titleMaxLines = 1,
    super.key,
  });

  final String title;
  final IconData? icon;
  final Widget? leading;
  final String? subtitle;
  final Widget? subtitleWidget;
  final Color? subtitleColor;
  final String? value;
  final Widget? trailing;
  final VoidCallback? onTap;
  final void Function(Rect anchor)? onTapAnchor;
  final bool destructive;
  final int titleMaxLines;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final hasSubtitle = subtitle != null || subtitleWidget != null;
    final tappable = onTap != null || onTapAnchor != null;
    final leadingWidget = leading;
    final iconWidget = icon;
    final titleColor = destructive ? scheme.error : scheme.onSurface;

    void handleTap() {
      final anchorCallback = onTapAnchor;
      if (anchorCallback == null) {
        onTap?.call();
        return;
      }
      final anchor = anchorRect(context);
      if (anchor != null) anchorCallback(anchor);
    }

    return InkWell(
      borderRadius: BorderRadius.circular(14),
      onTap: tappable ? handleTap : null,
      child: ConstrainedBox(
        constraints: BoxConstraints(minHeight: hasSubtitle ? 62 : 52),
        child: Padding(
          padding: EdgeInsets.fromLTRB(16, 8, trailing != null ? 6 : (tappable ? 12 : 16), 8),
          child: Row(
            children: [
              if (leadingWidget != null) ...[
                leadingWidget,
                const SizedBox(width: 12),
              ] else if (iconWidget != null) ...[
                Icon(iconWidget, size: 20, color: destructive ? scheme.error : scheme.onSurfaceVariant),
                const SizedBox(width: 12),
              ],
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      title,
                      style: TextStyle(fontSize: 15, height: 1.4, color: titleColor),
                      maxLines: titleMaxLines,
                      overflow: TextOverflow.ellipsis,
                    ),
                    if (subtitle != null)
                      Padding(
                        padding: const EdgeInsets.only(top: 2),
                        child: Text(
                          subtitle!,
                          style: TextStyle(fontSize: 12, height: 1.45, color: subtitleColor ?? scheme.onSurfaceVariant),
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    if (subtitleWidget != null) Padding(padding: const EdgeInsets.only(top: 2), child: subtitleWidget!),
                  ],
                ),
              ),
              if (value != null)
                Flexible(
                  child: Padding(
                    padding: const EdgeInsets.only(left: 12),
                    child: Text(
                      value!,
                      style: TextStyle(fontSize: 14, color: scheme.onSurfaceVariant),
                      textAlign: TextAlign.right,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ),
              if (trailing != null) Padding(padding: const EdgeInsets.only(left: 6), child: trailing!),
              if (tappable && trailing == null) ...[
                const SizedBox(width: 2),
                Icon(Icons.chevron_right_rounded, size: 18, color: scheme.onSurfaceVariant),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
