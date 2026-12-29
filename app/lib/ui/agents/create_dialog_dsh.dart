import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../client/dto.dart';
import '../../state/dsh_state.dart';
import 'effort_picker.dart';

// 选中的模型与默认路由相同且未指定思考深度时返回 null（沿用引擎默认）
DshModelRef? resolveDshModelRef(ModelsCatalog catalog, String modelKey, String effortId) {
  final defaultRef = catalog.defaultRef;
  final defaultKey = defaultRef == null ? '' : '${defaultRef.provider}/${defaultRef.model}';
  final key = modelKey.isEmpty ? defaultKey : modelKey;
  if (key.isEmpty) return null;
  final slash = key.indexOf('/');
  if (slash <= 0 || slash == key.length - 1) return null;
  final effort = effortId.isEmpty ? null : effortId;
  if (key == defaultKey && effort == null) return null;
  return DshModelRef(provider: key.substring(0, slash), model: key.substring(slash + 1), reasoningEffort: effort);
}

// DSH 原生模型 + 思考深度：可选档位随 /api/dsh/models 目录中当前模型的 reasoning 变化
class DshModelSection extends ConsumerStatefulWidget {
  const DshModelSection({required this.onChanged, super.key});

  final ValueChanged<DshModelRef?> onChanged;

  @override
  ConsumerState<DshModelSection> createState() => _DshModelSectionState();
}

class _DshModelSectionState extends ConsumerState<DshModelSection> {
  String _modelKey = '';
  String _effortId = '';

  @override
  Widget build(BuildContext context) {
    final catalogue = ref.watch(dshModelsProvider);
    final theme = Theme.of(context);
    final greyStyle = theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant);
    return catalogue.when(
      loading: () => Text('模型目录加载中…', style: greyStyle),
      error: (_, _) => Text('模型目录不可用，将使用引擎默认模型', style: greyStyle),
      data: (catalog) {
        final defaultRef = catalog.defaultRef;
        final defaultKey = defaultRef == null ? '' : '${defaultRef.provider}/${defaultRef.model}';
        final options = [
          for (final group in catalog.groups)
            for (final model in group.models)
              (value: '${group.id}/${model.id}', label: '${model.name}（${group.name}）'),
        ];
        if (options.isEmpty) return Text('无可用模型，将使用引擎默认模型', style: greyStyle);
        final selectedKey = _modelKey.isEmpty ? defaultKey : _modelKey;
        ModelOption? selectedModel;
        for (final group in catalog.groups) {
          for (final model in group.models) {
            if ('${group.id}/${model.id}' == selectedKey) selectedModel = model;
          }
        }
        final efforts = selectedModel?.efforts ?? const <DshEffort>[];
        final defaultEffort = selectedModel?.defaultEffort ?? (selectedKey == defaultKey ? defaultRef?.reasoningEffort : null);
        String? defaultEffortName;
        for (final effort in efforts) {
          if (effort.id == defaultEffort) defaultEffortName = effort.name;
        }
        final modelField = DropdownButtonFormField<String>(
          initialValue: selectedKey,
          isExpanded: true,
          decoration: const InputDecoration(labelText: '模型（可选）'),
          items: [
            DropdownMenuItem(
              value: defaultKey,
              child: Text(defaultRef == null ? '引擎默认' : '引擎默认（${defaultRef.provider}/${defaultRef.model}）', overflow: TextOverflow.ellipsis),
            ),
            for (final option in options)
              if (option.value != defaultKey)
                DropdownMenuItem(value: option.value, child: Text(option.label, overflow: TextOverflow.ellipsis)),
          ],
          // 换模型后思考深度档位跟着模型目录变，选择回落默认
          onChanged: (value) {
            setState(() {
              _modelKey = value ?? '';
              _effortId = '';
            });
            widget.onChanged(resolveDshModelRef(catalog, _modelKey, _effortId));
          },
        );
        if (efforts.isEmpty) return modelField;
        return Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            modelField,
            const SizedBox(height: 12),
            DropdownButtonFormField<String>(
              key: ValueKey('dsh-effort-$selectedKey'),
              initialValue: _effortId,
              decoration: const InputDecoration(labelText: '思考深度（可选）'),
              items: [
                DropdownMenuItem(value: '', child: Text(defaultEffort == null ? '默认' : '默认（${effortLabel(defaultEffort, defaultEffortName)}）')),
                for (final effort in efforts)
                  DropdownMenuItem(value: effort.id, child: Text(effortLabel(effort.id, effort.name))),
              ],
              onChanged: (value) {
                setState(() => _effortId = value ?? '');
                widget.onChanged(resolveDshModelRef(catalog, _modelKey, _effortId));
              },
            ),
          ],
        );
      },
    );
  }
}
