import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../client/dsh_api.dart' as dsh_api;
import '../client/dto_mcp.dart';

// 技能按会话可见（会话决定技能来源目录），不跨会话缓存；autoDispose 随页面/弹层释放
final skillsProvider = FutureProvider.autoDispose.family<List<SkillInfo>, String>(
  (ref, sessionId) => dsh_api.fetchDshSkills(sessionId),
);
