import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../client/dto_dsh.dart';
import '../../state/dsh_state.dart';
import '../agents/anchored_picker.dart';
import '../agents/effort_picker.dart';
import '../common/guard.dart';

// 宿主权限预设里的高危档（绕过全部确认），胶囊/菜单警示色且选择前二次确认
const dshDangerousPresets = {'danger-full-access'};

String dshModelLabel(ModelsCatalog? catalog, DshModelRef? ref) {
  final target = ref ?? _defaultRef(catalog);
  if (target == null) return '引擎默认';
  final option = dshModelOption(catalog, target);
  return option?.name ?? target.model;
}

String dshEffortLabel(ModelsCatalog? catalog, DshModelRef? ref) {
  final effort = ref?.reasoningEffort;
  if (effort == null || effort.isEmpty) return '默认';
  final option = dshModelOption(catalog, ref ?? _defaultRef(catalog));
  String? name;
  for (final item in option?.efforts ?? const <DshEffort>[]) {
    if (item.id == effort) name = item.name;
  }
  return effortLabel(effort, name);
}

List<DshEffort> dshEffortsFor(ModelsCatalog? catalog, DshModelRef? ref) {
  return dshModelOption(catalog, ref ?? _defaultRef(catalog))?.efforts ?? const <DshEffort>[];
}

String dshPermissionLabel(DshPermissionCatalog? catalog, String? preset) {
  final effective = preset == null || preset.isEmpty ? catalog?.defaultPreset : preset;
  if (effective == null || effective.isEmpty) return '默认权限';
  for (final option in catalog?.options ?? const <DshPermissionOption>[]) {
    if (option.value == effective) return option.name;
  }
  return effective;
}

String formatDshTime(int? ms) {
  if (ms == null || ms <= 0) return '—';
  final time = DateTime.fromMillisecondsSinceEpoch(ms).toLocal();
  String two(int value) => value.toString().padLeft(2, '0');
  return '${time.year}-${two(time.month)}-${two(time.day)} ${two(time.hour)}:${two(time.minute)}:${two(time.second)}';
}

DshModelRef? _defaultRef(ModelsCatalog? catalog) {
  final ref = catalog?.defaultRef;
  return ref == null ? null : DshModelRef(provider: ref.provider, model: ref.model);
}

// 按 provider/model 找目录项（efforts/defaultEffort 的唯一来源）
ModelOption? dshModelOption(ModelsCatalog? catalog, DshModelRef? ref) {
  if (catalog == null || ref == null) return null;
  for (final group in catalog.groups) {
    if (group.id != ref.provider) continue;
    for (final model in group.models) {
      if (model.id == ref.model) return model;
    }
  }
  return null;
}

bool _sameModel(DshModelRef? a, DshModelRef? b) => a != null && b != null && a.provider == b.provider && a.model == b.model;

class DshModelChoice {
  const DshModelChoice(this.ref);

  final DshModelRef ref;
}

Future<DshModelChoice?> showDshModelPicker(BuildContext context, {required Rect anchor, required DshModelRef? current}) {
  return showAnchoredPicker<DshModelChoice>(context, anchor: anchor, title: '模型', children: [_DshModelOptions(current: current)]);
}

class _DshModelOptions extends ConsumerWidget {
  const _DshModelOptions({required this.current});

  final DshModelRef? current;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return ref
        .watch(dshModelsProvider)
        .when(
          loading: () => const Padding(
            padding: EdgeInsets.symmetric(vertical: 12),
            child: Center(child: SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2))),
          ),
          error: (_, _) => ListTile(
            dense: true,
            leading: const Icon(Icons.cloud_off, size: 18),
            title: const Text('模型目录拉取失败', style: TextStyle(fontSize: 13)),
            trailing: TextButton(onPressed: () => ref.invalidate(dshModelsProvider), child: const Text('重试')),
          ),
          data: (catalog) {
            final defaultRef = _defaultRef(catalog);
            final rows = <Widget>[];
            if (defaultRef != null) {
              rows.add(
                ListTile(
                  dense: true,
                  leading: const Icon(Icons.memory_outlined, size: 18),
                  title: Text(
                    '引擎默认（${defaultRef.provider}/${defaultRef.model}）',
                    style: const TextStyle(fontSize: 13),
                    overflow: TextOverflow.ellipsis,
                  ),
                  trailing: _sameModel(current, defaultRef) ? const Icon(Icons.check, size: 16) : null,
                  onTap: () => Navigator.of(context).pop(DshModelChoice(defaultRef)),
                ),
              );
            }
            for (final group in catalog.groups) {
              for (final model in group.models) {
                if (defaultRef != null && group.id == defaultRef.provider && model.id == defaultRef.model) continue;
                final ref = DshModelRef(provider: group.id, model: model.id);
                rows.add(
                  ListTile(
                    dense: true,
                    leading: const Icon(Icons.memory_outlined, size: 18),
                    title: Text(model.name, style: const TextStyle(fontSize: 13)),
                    subtitle: Text('${group.name} · ${model.id}', style: const TextStyle(fontSize: 11)),
                    trailing: _sameModel(current, ref) ? const Icon(Icons.check, size: 16) : null,
                    onTap: () => Navigator.of(context).pop(DshModelChoice(ref)),
                  ),
                );
              }
            }
            if (rows.isEmpty) {
              return const ListTile(
                dense: true,
                leading: Icon(Icons.cloud_off, size: 18),
                title: Text('无可用模型', style: TextStyle(fontSize: 13)),
              );
            }
            return Column(mainAxisSize: MainAxisSize.min, children: rows);
          },
        );
  }
}

// 返回 null = 取消，'' = 恢复默认，其余 = 思考深度 id
Future<String?> showDshEffortPicker(
  BuildContext context, {
  required Rect anchor,
  required List<DshEffort> efforts,
  required String? current,
  String? defaultEffort,
}) {
  return showAnchoredPicker<String>(
    context,
    anchor: anchor,
    title: '思考深度',
    children: [_DshEffortOptions(efforts: efforts, current: current, defaultEffort: defaultEffort)],
  );
}

class _DshEffortOptions extends StatelessWidget {
  const _DshEffortOptions({required this.efforts, required this.current, this.defaultEffort});

  final List<DshEffort> efforts;
  final String? current;
  final String? defaultEffort;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    String? defaultName;
    for (final effort in efforts) {
      if (effort.id == defaultEffort) defaultName = effort.name;
    }
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        DefaultTile(
          icon: Icons.psychology_outlined,
          current: current,
          fallback: defaultEffort == null ? null : effortLabel(defaultEffort!, defaultName),
          onTap: () => Navigator.of(context).pop(''),
        ),
        for (final effort in efforts)
          ListTile(
            dense: true,
            leading: const Icon(Icons.psychology_outlined, size: 18),
            title: Text(effortLabel(effort.id, effort.name), style: theme.textTheme.bodyMedium?.copyWith(fontSize: 13)),
            subtitle: Text(effort.id, style: theme.textTheme.labelSmall),
            trailing: current == effort.id ? Icon(Icons.check, size: 16, color: theme.colorScheme.primary) : null,
            onTap: () => Navigator.of(context).pop(effort.id),
          ),
      ],
    );
  }
}

Future<String?> showDshPermissionPicker(
  BuildContext context, {
  required Rect anchor,
  required DshPermissionCatalog catalog,
  required String? current,
}) {
  return showAnchoredPicker<String>(
    context,
    anchor: anchor,
    title: '权限模式',
    children: [_DshPermissionOptions(catalog: catalog, current: current)],
  );
}

Future<bool> _confirmDangerousPreset(BuildContext context, DshPermissionOption option) async {
  final confirmed = await showDialog<bool>(
    context: context,
    builder: (context) => AlertDialog(
      icon: Icon(Icons.warning_amber_rounded, color: Theme.of(context).colorScheme.error),
      title: const Text('启用高风险模式'),
      content: Text('${option.description ?? option.name}\n该模式会绕过权限确认，Agent 的操作将无法被拦截，可能造成不可逆的修改。确定启用？'),
      actions: [
        TextButton(onPressed: () => Navigator.of(context).pop(false), child: const Text('取消')),
        FilledButton(
          style: FilledButton.styleFrom(backgroundColor: Theme.of(context).colorScheme.error),
          onPressed: () => Navigator.of(context).pop(true),
          child: const Text('仍要启用'),
        ),
      ],
    ),
  );
  return confirmed == true;
}

class _DshPermissionOptions extends StatelessWidget {
  const _DshPermissionOptions({required this.catalog, required this.current});

  final DshPermissionCatalog catalog;
  final String? current;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final error = theme.colorScheme.error;
    final effective = current ?? catalog.defaultPreset;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        for (final option in catalog.options)
          ListTile(
            dense: true,
            leading: Icon(
              dshDangerousPresets.contains(option.value) ? Icons.warning_amber_rounded : Icons.shield_outlined,
              size: 18,
              color: dshDangerousPresets.contains(option.value) ? error : null,
            ),
            title: Text(
              option.name,
              style: theme.textTheme.bodyMedium?.copyWith(
                fontSize: 13,
                color: dshDangerousPresets.contains(option.value) ? error : null,
              ),
            ),
            subtitle: option.description == null || option.description!.isEmpty
                ? null
                : Text(option.description!, style: theme.textTheme.labelSmall),
            trailing: effective == option.value ? Icon(Icons.check, size: 16, color: theme.colorScheme.primary) : null,
            onTap: () async {
              if (dshDangerousPresets.contains(option.value) && option.value != effective) {
                final confirmed = await _confirmDangerousPreset(context, option);
                if (!confirmed || !context.mounted) return;
              }
              if (context.mounted) Navigator.of(context).pop(option.value);
            },
          ),
      ],
    );
  }
}

Future<void> pickDshModelFlow(BuildContext context, WidgetRef ref, String sessionId, Rect anchor) async {
  final current = ref.read(dshSessionProvider(sessionId))?.projection?.modelRef;
  final choice = await showDshModelPicker(context, anchor: anchor, current: current);
  if (choice == null || !context.mounted) return;
  if (_sameModel(choice.ref, current)) return;
  await guardApi(context, () => ref.read(dshSessionProvider(sessionId).notifier).selectModel(choice.ref));
}

Future<void> pickDshEffortFlow(BuildContext context, WidgetRef ref, String sessionId, Rect anchor) async {
  final projection = ref.read(dshSessionProvider(sessionId))?.projection;
  if (projection == null) return;
  final catalog = ref.read(dshModelsProvider).value;
  final target = projection.modelRef ?? _defaultRef(catalog);
  if (target == null) return;
  final option = dshModelOption(catalog, target);
  final efforts = option?.efforts ?? const <DshEffort>[];
  if (efforts.isEmpty) return;
  final selection = await showDshEffortPicker(
    context,
    anchor: anchor,
    efforts: efforts,
    current: projection.modelRef?.reasoningEffort,
    defaultEffort: option?.defaultEffort,
  );
  if (selection == null || !context.mounted) return;
  final effort = selection.isEmpty ? null : selection;
  if (effort == projection.modelRef?.reasoningEffort) return;
  final next = DshModelRef(provider: target.provider, model: target.model, reasoningEffort: effort);
  await guardApi(context, () => ref.read(dshSessionProvider(sessionId).notifier).selectModel(next));
}

Future<void> pickDshPermissionFlow(BuildContext context, WidgetRef ref, String sessionId, Rect anchor) async {
  final catalog = ref.read(dshPermissionsProvider).value;
  if (catalog == null || catalog.options.isEmpty) return;
  final current = ref.read(dshSessionProvider(sessionId))?.projection?.permissionPreset ?? catalog.defaultPreset;
  final preset = await showDshPermissionPicker(context, anchor: anchor, catalog: catalog, current: current);
  if (preset == null || !context.mounted || preset == current) return;
  await guardApi(context, () => ref.read(dshSessionProvider(sessionId).notifier).setPermission(preset));
}
