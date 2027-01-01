import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../client/agents_api.dart' as agents_api;
import '../client/dto_memory.dart';

class BotMemoryController extends AsyncNotifier<BotMemory> {
  BotMemoryController(this.workspaceId);

  final String workspaceId;

  @override
  Future<BotMemory> build() => agents_api.fetchWorkspaceMemory(workspaceId);

  Future<void> save(String content) async {
    state = AsyncData(await agents_api.writeWorkspaceMemory(workspaceId, content));
  }
}

final botMemoryProvider = AsyncNotifierProvider.autoDispose.family<BotMemoryController, BotMemory, String>(
  BotMemoryController.new,
);
