import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../client/api.dart';
import '../client/dto_mcp.dart';
import 'session_stream.dart';

class McpConfigNotifier extends AsyncNotifier<McpState> {
  @override
  Future<McpState> build() async => McpState.fromJson(await getJson('/api/dsh/mcp'));

  Future<void> refresh() async {
    state = await AsyncValue.guard(() async => McpState.fromJson(await getJson('/api/dsh/mcp')));
  }

  int _revision() {
    final current = state.value;
    if (current == null) throw const ApiException(0, 'MCP 配置尚未加载');
    return current.revision;
  }

  Future<void> save(String name, McpServerEntry entry) async {
    final map = await postJson('/api/dsh/mcp/save', {
      'name': name,
      'entry': entry.toPayload(),
      'expectedRevision': _revision(),
    });
    state = AsyncData(McpState.fromJson(map));
  }

  Future<void> setEnabled(String name, bool enabled) async {
    final map = await postJson('/api/dsh/mcp/enabled', {
      'name': name,
      'enabled': enabled,
      'expectedRevision': _revision(),
    });
    state = AsyncData(McpState.fromJson(map));
  }

  Future<void> remove(String name) async {
    final map = await postJson('/api/dsh/mcp/delete', {'name': name, 'expectedRevision': _revision()});
    state = AsyncData(McpState.fromJson(map));
  }

  Future<McpProbeResult> probe(String name) async {
    final map = await postJson('/api/dsh/mcp/probe', {'name': name});
    return McpProbeResult.fromJson(map['probe'] as Map<String, dynamic>);
  }

  Future<void> restart(String name) async {
    await postJson('/api/dsh/mcp/restart', {'name': name});
  }
}

final mcpConfigProvider = AsyncNotifierProvider<McpConfigNotifier, McpState>(McpConfigNotifier.new);

// 宿主的 mcpManager/watch 帧即全量服务器状态；SSE 断线重连后首帧重建整个列表
class McpRunningNotifier extends Notifier<List<McpRunningServer>> {
  @override
  List<McpRunningServer> build() {
    try {
      final client = ref.read(sseClientFactoryProvider)(path: '/api/dsh/mcp/events', onFrame: _onFrame);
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
    state = [for (final item in servers) if (item is Map<String, dynamic>) McpRunningServer.fromJson(item)];
  }
}

final mcpRunningProvider = NotifierProvider<McpRunningNotifier, List<McpRunningServer>>(McpRunningNotifier.new);
