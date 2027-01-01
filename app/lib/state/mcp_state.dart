import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../client/api.dart';
import '../client/dsh_api.dart' as dsh_api;
import '../client/dto_mcp.dart';
import 'session_stream.dart';

class McpConfigController extends AsyncNotifier<McpState> {
  @override
  Future<McpState> build() async => dsh_api.fetchMcpState();

  Future<void> refresh() async {
    state = await AsyncValue.guard(() async => dsh_api.fetchMcpState());
  }

  int _revision() {
    final current = state.value;
    if (current == null) throw const ApiException(0, 'MCP 配置尚未加载');
    return current.revision;
  }

  Future<void> save(String name, McpServerEntry entry) async {
    state = AsyncData(await dsh_api.saveMcpServer(name, entry, _revision()));
  }

  Future<void> setEnabled(String name, bool enabled) async {
    state = AsyncData(await dsh_api.setMcpServerEnabled(name, enabled, _revision()));
  }

  Future<void> remove(String name) async {
    state = AsyncData(await dsh_api.deleteMcpServer(name, _revision()));
  }

  Future<McpProbeResult> probe(String name) => dsh_api.probeMcpServer(name);

  Future<void> restart(String name) => dsh_api.restartMcpServer(name);
}

final mcpConfigProvider = AsyncNotifierProvider<McpConfigController, McpState>(McpConfigController.new);

// 宿主的 mcpManager/watch 帧即全量服务器状态；SSE 断线重连后首帧重建整个列表
class McpRunningController extends Notifier<List<McpRunningServer>> {
  @override
  List<McpRunningServer> build() {
    try {
      final client = ref.read(sseClientFactoryProvider)(path: dsh_api.mcpStreamPath, onFrame: _onFrame);
      client.start();
      ref.onDispose(client.stop);
    } on UnsupportedError {
      // VM 测试平台没有 SSE：实时状态降级为空列表，分区仍按配置渲染
    }
    return const [];
  }

  void _onFrame(Map<String, dynamic> frame) {
    if (frame['kind'] != 'snapshot') return;
    final servers = frame['servers'];
    if (servers is! List) return;
    state = [
      for (final item in servers)
        if (item is Map<String, dynamic>) McpRunningServer.fromJson(item),
    ];
  }
}

final mcpRunningProvider = NotifierProvider<McpRunningController, List<McpRunningServer>>(McpRunningController.new);
