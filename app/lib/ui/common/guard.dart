import 'package:material_ui/material_ui.dart';

import '../../client/api.dart';

// 动作失败统一以 SnackBar 呈现 ApiException 消息
Future<void> guardApi(BuildContext context, Future<void> Function() action) async {
  try {
    await action();
  } on ApiException catch (error) {
    if (!context.mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(error.message)));
  }
}
