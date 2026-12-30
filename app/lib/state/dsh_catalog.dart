import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../client/dsh_api.dart' as dsh_api;
import '../client/dto.dart';

// 模型目录与会话列表分开拉：目录失败只影响新建时的下拉，不阻塞页面
final dshModelsProvider = FutureProvider.autoDispose<ModelsCatalog>((ref) => dsh_api.fetchDshModels());

final dshPermissionsProvider = FutureProvider.autoDispose<DshPermissionCatalog>((ref) => dsh_api.fetchDshPermissions());
