import 'package:material_ui/material_ui.dart';

class PillSegment<T> {
  const PillSegment(this.value, this.label);

  final T value;
  final String label;
}

/// 胶囊分段控件：等宽分段 + 滑动滑块；标签放不下时整体缩小而不折行（对齐 dsh-Go SegmentedPill 机制）
class SegmentedPill<T> extends StatelessWidget {
  const SegmentedPill({
    required this.segments,
    required this.selected,
    required this.onChanged,
    this.height = 36,
    super.key,
  }) : assert(segments.length > 0);

  final List<PillSegment<T>> segments;
  final T selected;
  final ValueChanged<T>? onChanged;
  final double height;

  static const _inset = 3.0;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final index = segments.indexWhere((segment) => segment.value == selected);
    final active = index < 0 ? 0 : index;
    return SizedBox(
      height: height,
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: scheme.surfaceContainerLowest,
          borderRadius: BorderRadius.circular(height / 2),
          border: Border.all(color: scheme.outlineVariant, width: 0.5),
        ),
        child: LayoutBuilder(
          builder: (context, constraints) {
            final segmentWidth = (constraints.maxWidth - _inset * 2) / segments.length;
            final radius = (height - _inset * 2) / 2;
            return Stack(
              children: [
                AnimatedPositioned(
                  duration: const Duration(milliseconds: 160),
                  curve: Curves.easeOutCubic,
                  top: _inset,
                  bottom: _inset,
                  left: _inset + active * segmentWidth,
                  width: segmentWidth,
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      color: scheme.surfaceContainerHighest,
                      borderRadius: BorderRadius.circular(radius),
                      border: Border.all(color: scheme.outline, width: 0.5),
                    ),
                  ),
                ),
                Positioned.fill(
                  child: Row(
                    children: [
                      for (final (i, segment) in segments.indexed)
                        Expanded(
                          child: Semantics(
                            button: true,
                            selected: i == active,
                            label: segment.label,
                            // excludeSemantics 会丢掉里面 GestureDetector 的 tap 动作，这里显式补上，读屏与语义点按才点得动
                            onTap: onChanged == null ? null : () => onChanged!(segment.value),
                            excludeSemantics: true,
                            child: GestureDetector(
                              behavior: HitTestBehavior.opaque,
                              onTap: onChanged == null ? null : () => onChanged!(segment.value),
                              child: Center(
                                child: Padding(
                                  padding: const EdgeInsets.symmetric(horizontal: 6),
                                  child: FittedBox(
                                    fit: BoxFit.scaleDown,
                                    child: Text(
                                      segment.label,
                                      maxLines: 1,
                                      softWrap: false,
                                      style: TextStyle(
                                        fontSize: 12.5,
                                        height: 1.1,
                                        fontWeight: i == active ? FontWeight.w600 : FontWeight.w500,
                                        color: i == active ? scheme.onSurface : scheme.onSurfaceVariant,
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }
}
