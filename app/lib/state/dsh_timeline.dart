import 'dart:convert';

import '../client/dto_dsh.dart';
import 'dsh_projection.dart';
import 'dsh_protocol.dart';
import 'dsh_stream.dart';
import 'timeline.dart';

export 'dsh_projection.dart';

const _approvalOutcomes = <String, (String, String)>{
  'allowed-once': ('resolved', '已允许'),
  'rejected': ('failed', '已拒绝'),
  'cancelled': ('cancelled', '已取消'),
  'unavailable': ('failed', '不可用'),
};

const _maxToolOutput = 6000;

// DSH 宿主事件/流 → 复用外部 Agent 的时间线模型（Timeline + 卡片 / 回合分组 / 详情聚合）
class DshTimeline {
  DshTimeline() {
    _streams = DshStreamTracker(_timeline, () => _running = true);
  }

  factory DshTimeline.fromSnapshot(Map<String, dynamic> snapshot) {
    final timeline = DshTimeline();
    timeline._loadSnapshot(snapshot);
    return timeline;
  }

  final Timeline _timeline = Timeline();
  late final DshStreamTracker _streams;
  bool _running = false;
  String? _title;
  DshModelRef? _modelRef;
  String? _permissionPreset;
  String? _workingDirectory;
  int? _createdAtMs;
  int? _updatedAtMs;
  final Map<String, List<DshQueuedItem>> _inbox = {'next-turn': [], 'next-step': []};
  int? _turnStartMs;
  bool _hasUsage = false;
  int? _inInput;
  int? _inOutput;
  int? _inCacheRead;
  int? _inCacheWrite;
  int _seq = 0;

  DshProjection get projection => DshProjection(
    entries: _timeline.entries,
    running: _running,
    title: _title,
    modelRef: _modelRef,
    permissionPreset: _permissionPreset,
    workingDirectory: _workingDirectory,
    createdAtMs: _createdAtMs,
    updatedAtMs: _updatedAtMs,
    queue: List.unmodifiable([..._inbox['next-turn']!, ..._inbox['next-step']!]),
  );

  void _loadSnapshot(Map<String, dynamic> snapshot) {
    final header = asMap(snapshot['header']);
    _createdAtMs = intOf(header['createdAt']);
    final cwd = header['cwd'];
    if (cwd is String && cwd.isNotEmpty) _workingDirectory = cwd;
    final values = asMap(asMap(snapshot['projections'])['values']);
    final title = values['title'];
    if (title is String && title.isNotEmpty) _title = title;
    final wd = values['workingDirectory'];
    if (wd is String && wd.isNotEmpty) {
      _workingDirectory = wd;
    } else if (wd is Map) {
      final path = wd['path'] ?? wd['cwd'];
      if (path is String && path.isNotEmpty) _workingDirectory = path;
    }
    _modelRef = modelRefFrom(values['modelSelection']) ?? _modelRef;
    final currentPermission = asMap(values['permissions'])['currentValue'];
    if (currentPermission is String && currentPermission.isNotEmpty) _permissionPreset = currentPermission;
    final inbox = asMap(values['inbox']);
    for (final target in _inbox.keys) {
      final raw = inbox[target];
      if (raw is List) _inbox[target] = raw.whereType<Map>().map((item) => _queueItem(asMap(item))).toList();
    }
    final records = snapshot['records'];
    if (records is List) {
      for (final record in records) {
        if (record is Map && record['event'] is Map) _applyRawEvent(asMap(record['event']));
      }
    }
    _timeline.finalize(turnLive: _running);
  }

  DshQueuedItem _queueItem(Map<String, dynamic> message) {
    final id = message['id'];
    final text = message['text'];
    return DshQueuedItem(
      id: id is String && id.isNotEmpty ? id : 'queued-${_seq++}',
      text: text is String ? text : textOf(message['content']),
    );
  }

  void applyEvent(dynamic raw) {
    if (raw is Map) _applyRawEvent(asMap(raw));
  }

  void _applyRawEvent(Map<String, dynamic> event) {
    final type = event['type'];
    if (type is! String) return;
    final time = intOf(event['time']);
    if (time != null) _updatedAtMs = time;
    final data = asMap(event['data']);
    final seqId = event['seq'] != null ? event['seq'].toString() : 'e${_seq++}';
    switch (type) {
      case 'user/message':
        _applyUserMessage(data);
      case 'turn/start':
        _running = true;
        _turnStartMs = time;
        _resetUsage();
        _timeline.apply({'type': 'turn-start'});
      case 'turn/end':
        _applyTurnEnd(data, time);
      case 'assistant/message':
        _applyAssistantMessage(data, seqId);
      case 'tool/call':
        _applyToolCall(data, seqId);
      case 'tool/result':
        _applyToolResult(data);
      case 'approval/asked':
        _applyApprovalAsked(data);
      case 'approval/decided':
        _applyApprovalDecided(data);
      case 'session/title':
        if (data['title'] is String && (data['title'] as String).isNotEmpty) _title = data['title'] as String;
      case 'model/selection':
        _modelRef = modelRefFrom(data) ?? _modelRef;
      case 'permission/preset':
        final preset = data['preset'] ?? data['value'];
        if (preset is String && preset.isNotEmpty) _permissionPreset = preset;
      case 'agent/inbox/spliced':
        _applySplice(data);
    }
  }

  void _applyUserMessage(Map<String, dynamic> data) {
    // runtime-context 等系统注入消息不进时间线；仅用户自己发的消息渲染成气泡
    final kind = asMap(data['source'])['kind'];
    if (kind is String && kind != 'user') return;
    _timeline.apply({'type': 'user-message', 'text': textOf(data['content'])});
  }

  void _applyAssistantMessage(Map<String, dynamic> data, String seqId) {
    final content = asMap(data['message'])['content'];
    final reasoning = StringBuffer();
    final text = StringBuffer();
    if (content is List) {
      for (final part in content) {
        if (part is! Map || part['text'] is! String) continue;
        if (part['type'] == 'reasoning') reasoning.write(part['text'] as String);
        if (part['type'] == 'text') text.write(part['text'] as String);
      }
    }
    final status = data['interrupted'] == true ? 'interrupted' : 'done';
    final attempt = _streams.take(intOf(data['turn']), intOf(data['step']));
    final reasoningText = reasoning.toString();
    final assistantText = text.toString();
    final reasoningId = attempt?.reasoningId;
    if (reasoningId != null) {
      _finalize(reasoningId, {'text': reasoningText, 'status': status});
    } else if (reasoningText.isNotEmpty) {
      _startItem('am-$seqId-r', 'reasoning', text: reasoningText);
      _finalize('am-$seqId-r', {'status': status});
    }
    final assistantId = attempt?.assistantId;
    if (assistantId != null) {
      _finalize(assistantId, {'text': assistantText, 'status': status});
    } else if (assistantText.isNotEmpty) {
      _startItem('am-$seqId', 'assistant', text: assistantText);
      _finalize('am-$seqId', {'status': status});
    }
    _accumulateUsage(data['usage']);
  }

  void _applyToolCall(Map<String, dynamic> data, String seqId) {
    final callId = data['callId'] is String ? data['callId'] as String : 'seq-$seqId';
    final name = data['name'] is String ? data['name'] as String : 'tool';
    final rawArgs = data['arguments'];
    final input = rawArgs is String ? rawArgs : (rawArgs == null ? null : jsonEncode(rawArgs));
    _timeline.apply({
      'type': 'item-start',
      'itemId': 'tool:$callId',
      'kind': 'tool',
      'status': 'running',
      'toolName': normalizeToolName(name),
      'title': toolTitle(name, input),
      'input': ?input,
    });
  }

  void _applyToolResult(Map<String, dynamic> data) {
    final message = asMap(data['message']);
    final source = asMap(message['source']);
    final callId = [
      message['toolCallId'],
      data['toolCallId'],
      source['callId'],
      data['callId'],
    ].whereType<String>().firstOrNull;
    if (callId == null) return;
    final error = data['error'];
    final isError = message['isError'] == true || data['isError'] == true || error != null;
    final output = capText(textOf(message['content']), _maxToolOutput);
    final errorText = error == null ? null : describeError(error);
    final combined = [if (output.isNotEmpty) output, ?errorText].join('\n');
    final meta = asMap(data['meta']);
    final diff = diffFromMeta(meta) ?? (isError ? null : createdFileDiff(meta, parseArgs(_timeline.items['tool:$callId']?.input)));
    final patch = <String, dynamic>{'status': isError ? 'failed' : 'done'};
    if (combined.isNotEmpty) patch['output'] = capText(combined, _maxToolOutput);
    if (diff != null) patch['diff'] = <String, dynamic>{'path': diff.path, 'oldText': diff.oldText, 'newText': diff.newText};
    _finalize('tool:$callId', patch);
  }

  void _applyApprovalAsked(Map<String, dynamic> data) {
    final id = data['id'] is String ? data['id'] as String : '${_seq++}';
    final toolName = data['toolName'] is String ? data['toolName'] as String : '';
    final reason = data['reason'];
    _timeline.apply({
      'type': 'item-start',
      'itemId': 'approval:$id',
      'kind': 'approval',
      'status': 'pending',
      'title': toolName.isEmpty ? '审批请求' : '工具审批：$toolName',
      if (reason is String && reason.isNotEmpty) 'detail': reason,
    });
  }

  void _applyApprovalDecided(Map<String, dynamic> data) {
    final id = data['id'];
    if (id is! String) return;
    final outcome = data['outcome'] is String ? data['outcome'] as String : '';
    final mapped = _approvalOutcomes[outcome] ?? ('resolved', outcome.isEmpty ? '已决议' : outcome);
    _finalize('approval:$id', {
      'status': mapped.$1,
      'decision': <String, dynamic>{'label': mapped.$2},
    });
  }

  void _applySplice(Map<String, dynamic> data) {
    final target = data['target'] is String && _inbox.containsKey(data['target']) ? data['target'] as String : 'next-turn';
    final list = _inbox[target]!;
    final start = intOf(data['start']) ?? list.length;
    final removed = intOf(data['removedCount']) ?? 0;
    if (removed > 0) {
      final from = start.clamp(0, list.length);
      list.removeRange(from, (start + removed).clamp(from, list.length));
    }
    final inserted = data['inserted'];
    if (inserted is List && inserted.isNotEmpty) {
      final items = inserted.whereType<Map>().map((item) => _queueItem(asMap(item))).toList();
      list.insertAll(start.clamp(0, list.length), items);
    }
  }

  void _applyTurnEnd(Map<String, dynamic> data, int? time) {
    final reason = asMap(data['reason']);
    final kind = reason['kind'] is String ? reason['kind'] as String : 'completed';
    final status = turnStatus(kind);
    if (status == 'error') {
      final message = reason['error'] is Map
          ? describeError(reason['error'])
          : (reason['message'] is String && (reason['message'] as String).isNotEmpty
                ? reason['message'] as String
                : describeError(reason));
      _timeline.apply({
        'type': 'item-start',
        'itemId': 'error-${_seq++}',
        'kind': 'error',
        'status': 'failed',
        'text': message,
      });
    }
    // 回合收尾一致性（镜像服务端 closeOpenItems）：驱动来不及收尾的条目补终态
    for (final item in _timeline.items.values.toList()) {
      if (item.finished) continue;
      final pending = item.kind == 'approval' || item.kind == 'question';
      _finalize(item.itemId, {'status': pending ? (item.status == 'pending' ? 'cancelled' : 'done') : 'interrupted'});
    }
    _streams.dropAll();
    final usage = _flushUsage(time);
    _timeline.apply({
      'type': 'turn-end',
      'status': status,
      'usage': ?usage,
    }, at: time == null ? null : DateTime.fromMillisecondsSinceEpoch(time));
    _running = false;
    _turnStartMs = null;
    _resetUsage();
  }

  void _startItem(String itemId, String kind, {String? text}) {
    _timeline.apply({'type': 'item-start', 'itemId': itemId, 'kind': kind, 'status': 'running', 'text': ?text});
  }

  void _finalize(String itemId, Map<String, dynamic> patch) {
    _timeline.apply({'type': 'item-final', 'itemId': itemId, 'patch': patch});
  }

  void _accumulateUsage(dynamic raw) {
    if (raw is! Map) return;
    int? nonNegative(dynamic value) => value is num && value >= 0 ? value.round() : null;
    final input = nonNegative(raw['inputTokens']);
    final output = nonNegative(raw['outputTokens']);
    final cacheRead = nonNegative(raw['cacheReadTokens']);
    final cacheWrite = nonNegative(raw['cacheWriteTokens']);
    if (input == null && output == null && cacheRead == null && cacheWrite == null) return;
    _hasUsage = true;
    if (input != null) _inInput = (_inInput ?? 0) + input;
    if (output != null) _inOutput = (_inOutput ?? 0) + output;
    if (cacheRead != null) _inCacheRead = (_inCacheRead ?? 0) + cacheRead;
    if (cacheWrite != null) _inCacheWrite = (_inCacheWrite ?? 0) + cacheWrite;
  }

  void _resetUsage() {
    _hasUsage = false;
    _inInput = null;
    _inOutput = null;
    _inCacheRead = null;
    _inCacheWrite = null;
  }

  Map<String, dynamic>? _flushUsage(int? endTime) {
    if (!_hasUsage) return null;
    final usage = <String, dynamic>{};
    final start = _turnStartMs;
    if (start != null && endTime != null && endTime >= start) usage['durationMs'] = endTime - start;
    if (_inInput != null) usage['inputTokens'] = _inInput;
    if (_inOutput != null) usage['outputTokens'] = _inOutput;
    if (_inCacheRead != null) usage['cacheReadTokens'] = _inCacheRead;
    if (_inCacheWrite != null) usage['cacheCreationTokens'] = _inCacheWrite;
    return usage;
  }

  void applyStreamFrame(dynamic raw) {
    if (raw is Map) _streams.applyFrame(asMap(raw));
  }
}
