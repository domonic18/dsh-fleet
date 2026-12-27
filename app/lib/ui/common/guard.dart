import 'package:material_ui/material_ui.dart';

import '../../client/api.dart';

// 动作失败统一以 SnackBar 呈现 ApiException 消息；独立成文件是因为依赖 package:web，
// 放进 widgets.dart 会让纯 widget 测试在 VM 平台加载失败
Future<void> guardApi(BuildContext context, Future<void> Function() action) async {
  try {
    await action();
  } on ApiException catch (error) {
    if (!context.mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(error.message)));
  }
}
