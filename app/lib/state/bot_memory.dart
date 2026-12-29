import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../client/api.dart';
import '../client/dto_memory.dart';

BotMemory _memoryOf(Map<String, dynamic> map) => BotMemory.fromJson(map['memory'] as Map<String, dynamic>);

class BotMemoryController extends AsyncNotifier<BotMemory> {
  BotMemoryController(this.workspaceId);

  final String workspaceId;

  @override
  Future<BotMemory> build() async {
    final map = await getJson('/api/agents/workspace/memory?id=${Uri.encodeQueryComponent(workspaceId)}');
    return _memoryOf(map);
  }

  Future<void> save(String content) async {
    final map = await postJson('/api/agents/workspace/memory/write', {'id': workspaceId, 'content': content});
    state = AsyncData(_memoryOf(map));
  }
}

final botMemoryProvider = AsyncNotifierProvider.autoDispose
    .family<BotMemoryController, BotMemory, String>(BotMemoryController.new);
