import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../client/api.dart';
import '../client/dto.dart';
import 'app_state.dart';
import 'settings_state.dart';

class AgentInstallProgress {
  const AgentInstallProgress({required this.running, required this.stage, required this.lines, this.error});

  final bool running;
  final String stage;
  final List<String> lines;
  final String? error;

  String? get latestLine => lines.isEmpty ? null : lines.last;
}

// 安装任务跑在服务端（比页面活得久）：这里只镜像进度；关页再点「安装」会加入同一任务
class AgentInstallsNotifier extends Notifier<Map<String, AgentInstallProgress>> {
  static const _pollInterval = Duration(seconds: 1);
  static const _maxPollFailures = 10;

  @override
  Map<String, AgentInstallProgress> build() => const {};

  bool isRunning(String agentId) => state[agentId]?.running ?? false;

  // 返回 null = 成功，或本次只是加入已在跑的任务；否则为失败原因
  Future<String?> install(String agentId) async {
    if (isRunning(agentId)) return null;
    await postJson('/api/agents/install/start', {'agentId': agentId});
    _set(agentId, const AgentInstallProgress(running: true, stage: 'starting', lines: []));
    return _poll(agentId);
  }

  Future<String?> _poll(String agentId) async {
    var failures = 0;
    while (isRunning(agentId)) {
      await Future<void>.delayed(_pollInterval);
      final AgentInstallStatus status;
      try {
        status = AgentInstallStatus.fromJson(await getJson('/api/agents/install/status?agentId=${Uri.encodeQueryComponent(agentId)}'));
        failures = 0;
      } catch (_) {
        // 单次轮询失败不打断：服务端任务仍在跑
        if (++failures >= _maxPollFailures) return _fail(agentId, '无法获取安装进度，请确认服务仍在运行');
        continue;
      }
      if (status.running) {
        _set(agentId, AgentInstallProgress(running: true, stage: status.stage, lines: status.lines));
        continue;
      }
      final result = status.result;
      if (result == null) return _fail(agentId, '安装被中断（服务可能已重启）');
      if (!result.ok) return _fail(agentId, result.error ?? '安装失败');
      state = {...state}..remove(agentId);
      // 安装会改写 Agent 目录（command 指向新二进制），两份快照一起刷新
      await Future.wait([ref.read(appStateProvider.notifier).refresh(), ref.read(agentDirectoryProvider.notifier).refresh()]);
      return null;
    }
    return state[agentId]?.error;
  }

  String? _fail(String agentId, String error) {
    _set(agentId, AgentInstallProgress(running: false, stage: 'failed', lines: state[agentId]?.lines ?? const [], error: error));
    return error;
  }

  void _set(String agentId, AgentInstallProgress progress) {
    state = {...state, agentId: progress};
  }

  void dismiss(String agentId) {
    if (state.containsKey(agentId)) state = {...state}..remove(agentId);
  }
}

final agentInstallsProvider = NotifierProvider<AgentInstallsNotifier, Map<String, AgentInstallProgress>>(AgentInstallsNotifier.new);
