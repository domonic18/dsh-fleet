import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../client/agents_api.dart' as agents_api;
import '../client/dto.dart';

// 模型目录与会话列表分开拉：codex 走 app-server 探测较慢，失败只影响下拉
final agentModelsProvider = FutureProvider.autoDispose.family<List<AgentModel>, String>(
  (ref, agentId) => agents_api.fetchAgentModels(agentId),
);
