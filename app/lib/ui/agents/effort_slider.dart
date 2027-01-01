import 'package:material_ui/material_ui.dart';

import '../common/anchored_menu.dart';

/// 思考深度档位（id + 展示名）；空 id 的「默认」由滑杆组件补在最左
class EffortLevel {
  const EffortLevel(this.id, this.label);

  final String id;
  final String label;
}

// 各档位效果说明（Codex 式弹层标题下方的提示，自写措辞）
const _levelNotes = {
  'off': '关闭思考，直接回答',
  'none': '关闭思考，直接回答',
  'minimal': '几乎没有额外思考，响应最快',
  'low': '轻量思考，响应更快',
  'medium': '平衡思考的深度与速度',
  'high': '更充分的推理，耗时更长',
  'xhigh': '深度推理，耗时与消耗更高',
  'max': '最深的推理，耗时与消耗最高',
};

/// 思考深度展示里「默认」项的说明（Agent 默认 / 引擎默认由调用方给出）
String effortLevelNote(String id, String defaultNote) => id.isEmpty ? defaultNote : (_levelNotes[id] ?? '');

// 返回 null = 取消，'' = 恢复默认，其余 = 思考深度 id；Codex 式滑杆弹层，锚定在输入框内胶囊上方
Future<String?> showEffortSlider(
  BuildContext context, {
  required Rect anchor,
  required List<EffortLevel> levels,
  required String? current,
  required String subtitle,
  String defaultNote = '沿用 Agent 默认思考深度',
}) {
  return showAnchoredMenu<String>(
    context,
    anchor: anchor,
    minWidth: 300,
    dismissLabel: '关闭思考深度选择',
    child: EffortSliderMenu(levels: levels, current: current, subtitle: subtitle, defaultNote: defaultNote),
  );
}

class EffortSliderMenu extends StatefulWidget {
  const EffortSliderMenu({
    required this.levels,
    required this.current,
    required this.subtitle,
    required this.defaultNote,
    super.key,
  });

  final List<EffortLevel> levels;
  final String? current;
  final String subtitle;
  final String defaultNote;

  @override
  State<EffortSliderMenu> createState() => _EffortSliderMenuState();
}

class _EffortSliderMenuState extends State<EffortSliderMenu> {
  late int _index;

  List<EffortLevel> get _all => [const EffortLevel('', '默认'), ...widget.levels];

  @override
  void initState() {
    super.initState();
    final current = widget.current ?? '';
    final found = _all.indexWhere((level) => level.id == current);
    _index = found < 0 ? 0 : found;
  }

  void _setIndex(int index) {
    final next = index.clamp(0, _all.length - 1);
    if (next == _index) return;
    setState(() => _index = next);
  }

  void _commit() => Navigator.of(context).pop(_all[_index].id);

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final all = _all;
    final selected = all[_index];
    final note = effortLevelNote(selected.id, widget.defaultNote);
    final muted = theme.textTheme.labelSmall?.copyWith(color: scheme.onSurfaceVariant);
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 6, 16, 12),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              SizedBox(width: 32, child: Icon(Icons.bolt_rounded, size: 18, color: scheme.onSurfaceVariant)),
              Expanded(
                child: Text(
                  selected.label,
                  textAlign: TextAlign.center,
                  style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w600),
                ),
              ),
              SizedBox(
                width: 32,
                child: IconButton(
                  tooltip: '恢复默认',
                  padding: EdgeInsets.zero,
                  iconSize: 18,
                  visualDensity: VisualDensity.compact,
                  onPressed: _index == 0 ? null : () => Navigator.of(context).pop(''),
                  icon: const Icon(Icons.restart_alt_rounded),
                ),
              ),
            ],
          ),
          Text(
            widget.subtitle,
            textAlign: TextAlign.center,
            style: theme.textTheme.labelMedium?.copyWith(color: scheme.onSurfaceVariant),
            overflow: TextOverflow.ellipsis,
          ),
          const SizedBox(height: 8),
          SizedBox(
            height: 18,
            child: Text(note, textAlign: TextAlign.center, style: muted, overflow: TextOverflow.ellipsis),
          ),
          const SizedBox(height: 8),
          _EffortSliderTrack(
            count: all.length,
            index: _index,
            label: selected.label,
            onChanged: _setIndex,
            onCommit: _commit,
          ),
          const SizedBox(height: 4),
          Text('切换后自下一条消息起生效', textAlign: TextAlign.center, style: muted),
        ],
      ),
    );
  }
}

class _EffortSliderTrack extends StatelessWidget {
  const _EffortSliderTrack({
    required this.count,
    required this.index,
    required this.label,
    required this.onChanged,
    required this.onCommit,
  });

  final int count;
  final int index;
  final String label;
  final ValueChanged<int> onChanged;
  final VoidCallback onCommit;

  static const _knob = 26.0;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Semantics(
      slider: true,
      label: '思考深度',
      value: label,
      child: LayoutBuilder(
        builder: (context, constraints) {
          final usable = constraints.maxWidth - _knob;
          int indexAt(double dx) {
            if (count <= 1) return 0;
            final ratio = ((dx - _knob / 2) / usable).clamp(0.0, 1.0);
            return (ratio * (count - 1)).round();
          }

          return GestureDetector(
            key: const ValueKey('effort-slider'),
            behavior: HitTestBehavior.opaque,
            onTapUp: (details) {
              onChanged(indexAt(details.localPosition.dx));
              onCommit();
            },
            onHorizontalDragUpdate: (details) => onChanged(indexAt(details.localPosition.dx)),
            onHorizontalDragEnd: (_) => onCommit(),
            child: SizedBox(
              height: 36,
              child: Stack(
                children: [
                  Positioned(
                    left: _knob / 2,
                    right: _knob / 2,
                    top: 13,
                    height: 10,
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(5),
                        gradient: LinearGradient(colors: [scheme.primary.withValues(alpha: 0.35), scheme.primary]),
                      ),
                    ),
                  ),
                  Positioned(
                    left: count <= 1 ? 0 : (index / (count - 1)) * usable,
                    top: 5,
                    child: Container(
                      width: _knob,
                      height: _knob,
                      decoration: BoxDecoration(
                        color: scheme.onSurface,
                        shape: BoxShape.circle,
                        boxShadow: [
                          BoxShadow(
                            color: scheme.shadow.withValues(alpha: 0.4),
                            blurRadius: 6,
                            offset: const Offset(0, 2),
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }
}
