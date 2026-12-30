// server/src/agents/conversation.ts 的 Dart 镜像：客户端用 snapshot+实时帧增量重建时间线
// 改动须与 server 侧同步（META_KEYS、switch 分支、finalize 语义）
import '../client/dto.dart';
import '../client/turn_usage.dart';

const metaKeys = [
  'text',
  'title',
  'detail',
  'toolName',
  'input',
  'diff',
  'requestId',
  'options',
  'questions',
  'status',
  'output',
  'decision',
  'answers',
  'exitCode',
];

String normalizeStatus(dynamic status) => status is String && status.isNotEmpty ? status : 'running';

// 事件记录落库/广播带 ISO 时间串；解析失败返回 null（旧数据或测试缺省）
DateTime? parseEventTime(dynamic raw) {
  if (raw is! String || raw.isEmpty) return null;
  return DateTime.tryParse(raw)?.toLocal();
}

class DiffInfo {
  const DiffInfo({required this.path, required this.oldText, required this.newText});

  final String path;
  final String oldText;
  final String newText;

  static DiffInfo? fromJson(dynamic raw) {
    if (raw is! Map<String, dynamic>) return null;
    final path = raw['path'];
    if (path is! String) return null;
    String text(String key) => raw[key] is String ? raw[key] as String : '';
    return DiffInfo(path: path, oldText: text('oldText'), newText: text('newText'));
  }
}

class TimelineItem {
  TimelineItem({required this.itemId, required this.kind, required this.status});

  final String itemId;
  final String kind;
  String status;
  bool finished = false;
  String? text;
  String? title;
  String? detail;
  String? toolName;
  String? input;
  DiffInfo? diff;
  String? requestId;
  List<Map<String, dynamic>>? options;
  List<Map<String, dynamic>>? questions;
  String? output;
  Map<String, dynamic>? decision;
  Map<String, dynamic>? answers;
  int? exitCode;

  void patch(String key, dynamic value) {
    switch (key) {
      case 'text':
        text = value as String;
      case 'title':
        title = value as String;
      case 'detail':
        detail = value as String;
      case 'toolName':
        toolName = value as String;
      case 'input':
        input = value as String;
      case 'diff':
        diff = DiffInfo.fromJson(value);
      case 'requestId':
        requestId = value as String;
      case 'options':
        options = (value as List).cast<Map<String, dynamic>>();
      case 'questions':
        questions = (value as List).cast<Map<String, dynamic>>();
      case 'status':
        status = normalizeStatus(value);
      case 'output':
        output = value as String;
      case 'decision':
        decision = value as Map<String, dynamic>;
      case 'answers':
        answers = value as Map<String, dynamic>;
      case 'exitCode':
        exitCode = value as int;
    }
  }
}

sealed class TimelineEntry {
  const TimelineEntry();
}

class UserEntry extends TimelineEntry {
  const UserEntry(this.text, {this.attachments = const []});

  final String text;
  final List<AttachmentMeta> attachments;
}

class ItemEntry extends TimelineEntry {
  const ItemEntry(this.item);

  final TimelineItem item;
}

// 客户端投影（非 META_KEYS 变更）：服务端 turn-end 事件本就落库/回放，这里记下回合边界、统计与收尾时刻
class TurnEndEntry extends TimelineEntry {
  const TurnEndEntry(this.status, {this.usage, this.endedAt});

  final String status;
  final TurnUsage? usage;
  final DateTime? endedAt;
}

class TimelineProjection {
  const TimelineProjection({required this.entries, required this.turn});

  final List<TimelineEntry> entries;
  final String turn;
}

/// 已收尾的工具条目数：文件树与文件预览据此判断 Agent 是否刚改完文件（item-start 时还没落盘）
int finishedToolsIn(Iterable<TimelineEntry> entries) =>
    entries.where((entry) => entry is ItemEntry && entry.item.finished && entry.item.kind == 'tool').length;

class Timeline {
  final List<TimelineEntry> entries = [];
  final Map<String, TimelineItem> items = {};
  String _turn = 'idle';

  String get turn => _turn;

  TimelineItem? _patchItem(dynamic itemId, Map<String, dynamic> patch) {
    if (itemId is! String) return null;
    final item = items[itemId];
    if (item == null) return null;
    for (final key in metaKeys) {
      if (patch[key] != null) item.patch(key, patch[key]);
    }
    if (patch['status'] != null) item.status = normalizeStatus(patch['status']);
    return item;
  }

  void apply(dynamic raw, {DateTime? at}) {
    if (raw is! Map<String, dynamic>) return;
    final type = raw['type'];
    if (type is! String) return;
    switch (type) {
      case 'user-message':
        entries.add(
          UserEntry(
            raw['text'] is String ? raw['text'] as String : '',
            attachments: AttachmentMeta.listFrom(raw['attachments']),
          ),
        );
      case 'turn-start':
        _turn = 'running';
      case 'turn-end':
        _turn = 'idle';
        entries.add(
          TurnEndEntry(
            raw['status'] is String ? raw['status'] as String : 'ok',
            usage: TurnUsage.fromDynamic(raw['usage']),
            endedAt: at,
          ),
        );
      case 'item-start':
        _applyItemStart(raw);
      case 'item-update':
        _patchItem(raw['itemId'], (raw['patch'] as Map<String, dynamic>?) ?? const {});
      case 'item-final':
        final patch = raw['patch'] is Map<String, dynamic> ? Map<String, dynamic>.from(raw['patch'] as Map<String, dynamic>) : <String, dynamic>{};
        patch['status'] ??= 'done';
        final item = _patchItem(raw['itemId'], patch);
        if (item != null) item.finished = true;
      case 'item-delta':
        _applyDelta(raw);
    }
  }

  void _applyItemStart(Map<String, dynamic> event) {
    final itemId = event['itemId'];
    if (itemId is! String || itemId.isEmpty) return;
    final kind = event['kind'] is String ? event['kind'] as String : 'notice';
    final item = TimelineItem(itemId: itemId, kind: kind, status: normalizeStatus(event['status']));
    for (final key in metaKeys) {
      if (key != 'status' && event[key] != null) item.patch(key, event[key]);
    }
    if (kind == 'assistant' || kind == 'reasoning') {
      item.text ??= '';
    }
    if (kind == 'notice' || kind == 'error') {
      item.text ??= '';
      item.finished = true;
    }
    items[item.itemId] = item;
    entries.add(ItemEntry(item));
  }

  void _applyDelta(Map<String, dynamic> event) {
    final itemId = event['itemId'];
    if (itemId is! String) return;
    final item = items[itemId];
    if (item == null) return;
    final delta = event['delta'] is String ? event['delta'] as String : '';
    if (event['field'] == 'input') {
      item.input = '${item.input ?? ''}$delta';
    } else {
      item.text = '${item.text ?? ''}$delta';
    }
  }

  // 未 final 的条目视为中断：approval/question 记 cancelled，其余记 interrupted
  // turnLive：服务端回合仍在跑，未收尾的条目（进行中的工具/回复、待应答的审批/提问）只是还没结束，
  // 保持原状等实时帧的 item-final
  void finalize({bool turnLive = false}) {
    for (final item in items.values) {
      if (item.finished || turnLive) continue;
      item.finished = true;
      if (item.kind == 'approval' || item.kind == 'question') {
        if (item.status == 'pending') item.status = 'cancelled';
      } else {
        item.status = 'interrupted';
      }
    }
    if (_turn == 'running' && !turnLive) _turn = 'idle';
  }
}

/// 回放已落库事件重建时间线。turnLive = 服务端回合仍在跑，未收尾的条目保持原状
Timeline replayEvents(Iterable<dynamic> events, {required bool turnLive}) {
  final timeline = Timeline();
  for (final event in events) {
    timeline.apply(event);
  }
  timeline.finalize(turnLive: turnLive);
  return timeline;
}

/// 回放扫描得到的记录（`{at, event}`）：带上落库时刻，turn-end 据此得到收尾时间
Timeline replayRecords(Iterable<dynamic> records, {required bool turnLive}) {
  final timeline = Timeline();
  for (final record in records) {
    if (record is! Map) continue;
    timeline.apply(record['event'], at: parseEventTime(record['at']));
  }
  timeline.finalize(turnLive: turnLive);
  return timeline;
}

TimelineProjection projectEvents(Iterable<dynamic> events) {
  final timeline = replayEvents(events, turnLive: false);
  return TimelineProjection(entries: timeline.entries, turn: timeline.turn);
}
