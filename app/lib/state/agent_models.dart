import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../client/api.dart';
import '../client/dto.dart';

// 模型目录与会话列表分开拉：codex 走 app-server 探测较慢，失败只影响下拉
final agentModelsProvider = FutureProvider.autoDispose.family<List<AgentModel>, String>((ref, agentId) async {
  final map = await postJson('/api/agents/models', {'agentId': agentId});
  return ((map['models'] as List).cast<Map<String, dynamic>>()).map(AgentModel.fromJson).toList();
});
