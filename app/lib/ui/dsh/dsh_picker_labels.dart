
import '../../client/dto_dsh.dart';
import '../agents/list_groups.dart';
import '../agents/effort_picker.dart';

// 宿主权限预设里的高危档（绕过全部确认），胶囊/菜单警示色且选择前二次确认
const dshDangerousPresets = {'danger-full-access'};

String dshModelLabel(ModelsCatalog? catalog, DshModelRef? ref) {
  final target = ref ?? dshDefaultRef(catalog);
  if (target == null) return '引擎默认';
  final option = dshModelOption(catalog, target);
  return option?.name ?? target.model;
}

String dshEffortLabel(ModelsCatalog? catalog, DshModelRef? ref) {
  final effort = ref?.reasoningEffort;
  if (effort == null || effort.isEmpty) return '默认';
  final option = dshModelOption(catalog, ref ?? dshDefaultRef(catalog));
  String? name;
  for (final item in option?.efforts ?? const <DshEffort>[]) {
    if (item.id == effort) name = item.name;
  }
  return effortLabel(effort, name);
}

List<DshEffort> dshEffortsFor(ModelsCatalog? catalog, DshModelRef? ref) {
  return dshModelOption(catalog, ref ?? dshDefaultRef(catalog))?.efforts ?? const <DshEffort>[];
}

String dshPermissionLabel(DshPermissionCatalog? catalog, String? preset) {
  final effective = preset == null || preset.isEmpty ? catalog?.defaultPreset : preset;
  if (effective == null || effective.isEmpty) return '默认权限';
  for (final option in catalog?.options ?? const <DshPermissionOption>[]) {
    if (option.value == effective) return option.name;
  }
  return effective;
}

String formatDshTime(int? ms) => ms == null || ms <= 0 ? '—' : formatDateTime(DateTime.fromMillisecondsSinceEpoch(ms));

/// 目录的默认路由（没选模型时胶囊显示它）
DshModelRef? dshDefaultRef(ModelsCatalog? catalog) {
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
