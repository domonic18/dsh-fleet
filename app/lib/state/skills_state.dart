import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../client/api.dart';
import '../client/dto_mcp.dart';

// 技能按会话可见（会话决定技能来源目录），不跨会话缓存；autoDispose 随页面/弹层释放
final skillsProvider = FutureProvider.autoDispose.family<List<SkillInfo>, String>((ref, sessionId) async {
  final map = await getJson('/api/dsh/skills?sessionId=${Uri.encodeQueryComponent(sessionId)}');
  final skills = [
    for (final item in map['skills'] as List? ?? const [])
      if (item is Map<String, dynamic>) SkillInfo.fromJson(item),
  ]..sort((a, b) => a.name.compareTo(b.name));
  return skills;
});
