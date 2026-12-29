import 'package:material_ui/material_ui.dart';

import '../../client/dto_dsh.dart';
import '../theme/status_colors.dart';

// DSH 也是普通 Agent，界面统一称「DSH」：会话列表、新建对话框、头部、详情面板与设置页共用
const dshAgentLabel = 'DSH';

// 引擎状态 → 中文标签；未知值（旧宿主/测试桩）原样透传
String dshEngineLabel(String? state) => switch (state) {
  null => '未连接',
  'ready' => '可用',
  'starting' => '启动中',
  'idle' => '未启动',
  'stopping' => '停止中',
  'stopped' => '已停止',
  'error' => '异常',
  _ => state,
};

Color dshEngineColor(BuildContext context, String? state) {
  final colors = AppStatusColors.of(context);
  return switch (state) {
    'ready' => colors.ok,
    'starting' => colors.running,
    'error' => colors.failed,
    _ => colors.muted,
  };
}

// DSH 默认路由摘要：模型与 API 分区行与 DSH 设置页共用
String dshDefaultModelSummary(ModelsCatalog catalog) {
  final defaultRef = catalog.defaultRef;
  if (defaultRef == null) return '未配置默认路由，使用引擎默认模型';
  final total = catalog.groups.fold<int>(0, (sum, group) => sum + group.models.length);
  return '默认模型 ${defaultRef.provider}/${defaultRef.model} · $total 个可选模型';
}
