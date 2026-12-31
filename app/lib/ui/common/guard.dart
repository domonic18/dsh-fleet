import 'package:material_ui/material_ui.dart';

import '../../client/api.dart';
import 'notices.dart';

// 动作失败统一以 SnackBar 呈现 ApiException 消息；返回是否成功（调用方要按成败收尾时用）
Future<bool> guardApi(BuildContext context, Future<void> Function() action) async {
  try {
    await action();
    return true;
  } on ApiException catch (error) {
    if (context.mounted) showNotice(context, error.message);
    return false;
  }
}
