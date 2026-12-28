import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../client/api.dart';
import '../client/dto.dart';
import 'app_state.dart';

// Agent 目录（设置页可写）；保存/删除会改变合成目录，所以顺带刷新工作台 state 的 catalog
class AgentDirectoryNotifier extends AsyncNotifier<AgentDirectory> {
  @override
  Future<AgentDirectory> build() async => AgentDirectory.fromJson(await getJson('/api/agents/directory'));

  Future<void> refresh() async {
    state = await AsyncValue.guard(() async => AgentDirectory.fromJson(await getJson('/api/agents/directory')));
  }

  Future<void> saveAgent(Map<String, dynamic> input) async {
    await postJson('/api/agents/directory/save', input);
    await _mutate();
  }

  Future<void> removeAgent(String id) async {
    await postJson('/api/agents/directory/remove', {'id': id});
    await _mutate();
  }

  Future<void> _mutate() async {
    await refresh();
    await ref.read(appStateProvider.notifier).refresh();
  }
}

final agentDirectoryProvider = AsyncNotifierProvider<AgentDirectoryNotifier, AgentDirectory>(AgentDirectoryNotifier.new);
