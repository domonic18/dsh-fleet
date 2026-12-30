import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../client/api.dart';
import '../client/dto.dart';

// 模型目录与会话列表分开拉：目录失败只影响新建时的下拉，不阻塞页面
final dshModelsProvider = FutureProvider.autoDispose<ModelsCatalog>((ref) async {
  final map = await getJson('/api/dsh/models');
  return ModelsCatalog.fromJson(map['catalog'] as Map<String, dynamic>);
});

final dshPermissionsProvider = FutureProvider.autoDispose<DshPermissionCatalog>((ref) async {
  final map = await getJson('/api/dsh/permissions');
  return DshPermissionCatalog.fromJson(map['catalog'] as Map<String, dynamic>);
});
