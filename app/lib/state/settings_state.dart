import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../client/agents_api.dart' as agents_api;
import '../client/dto.dart';
import 'app_state.dart';

// Agent 目录（设置页可写）；保存/删除会改变合成目录，所以顺带刷新工作台 state 的 catalog
class AgentDirectoryController extends AsyncNotifier<AgentDirectory> {
  @override
  Future<AgentDirectory> build() async => agents_api.fetchAgentDirectory();

  Future<void> refresh() async {
    state = await AsyncValue.guard(() async => agents_api.fetchAgentDirectory());
  }

  Future<void> saveAgent(Map<String, dynamic> input) async {
    await agents_api.saveAgentEntry(input);
    await _mutate();
  }

  Future<void> removeAgent(String id) async {
    await agents_api.removeAgentEntry(id);
    await _mutate();
  }

  Future<void> _mutate() async {
    await refresh();
    await ref.read(appStateProvider.notifier).refresh();
  }
}

final agentDirectoryProvider = AsyncNotifierProvider<AgentDirectoryController, AgentDirectory>(
  AgentDirectoryController.new,
);
