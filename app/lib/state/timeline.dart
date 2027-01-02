// server/src/agents/timeline.ts 的 Dart 镜像：客户端用 snapshot+实时帧增量重建时间线
// 改动须与 server 侧同步（META_KEYS、switch 分支、finalize 语义）
import '../client/dto.dart';
import '../client/text_sanitize.dart';
import '../client/turn_usage.dart';
import 'timeline_item.dart';

export 'timeline_item.dart';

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
  'resolvedBy',
  'exitCode',
];

class TimelineProjection {
  const TimelineProjection({required this.entries, required this.turn});

  final List<TimelineEntry> entries;
  final ConversationStatus turn;
}

/// 已收尾的工具条目数：文件树与文件预览据此判断 Agent 是否刚改完文件（item-start 时还没落盘）
int finishedToolsIn(Iterable<TimelineEntry> entries) =>
    entries.where((entry) => entry is ItemEntry && entry.item.finished && entry.item.kind == ItemKind.tool).length;

class Timeline {
  final List<TimelineEntry> entries = [];
  final Map<String, TimelineItem> items = {};
  ConversationStatus _turn = ConversationStatus.idle;

  ConversationStatus get turn => _turn;

  // —— 类型化入口：非线格式来源（DSH 宿主事件）直接调这些方法，线格式由 apply 解析后转调同一套 ——

  void startTurn() => _turn = ConversationStatus.running;

  void endTurn(TurnStatus status, {TurnUsage? usage, DateTime? at}) {
    _turn = ConversationStatus.idle;
    entries.add(TurnEndEntry(status, usage: usage, endedAt: at));
  }

  void addUserMessage(
    String text, {
    List<AttachmentMeta> attachments = const [],
    String? origin,
    MessageOrigin? originDetail,
  }) => entries.add(UserEntry(text, attachments: attachments, origin: origin, originDetail: originDetail));

  void startItem({
    required String itemId,
    required ItemKind kind,
    ItemStatus status = ItemStatus.running,
    String? text,
    String? title,
    String? detail,
    String? toolName,
    String? input,
  }) => _openItem(itemId, kind, status, {
    'text': ?text,
    'title': ?title,
    'detail': ?detail,
    'toolName': ?toolName,
    'input': ?input,
  });

  void finishItem(String itemId, ItemPatch patch) {
    final item = items[itemId];
    if (item == null) return;
    if (patch.status != null) item.status = patch.status!;
    if (patch.text != null) item.patch('text', patch.text);
    if (patch.output != null) item.patch('output', patch.output);
    if (patch.diff != null) item.diff = patch.diff!.redacted();
    if (patch.decisionLabel != null) item.decision = {'label': patch.decisionLabel};
    item.finished = true;
  }

  // 增量按块清洗：跨块边界被切断的凭据认不出，回合收尾的全文补丁会再过一遍
  void appendDelta(String itemId, String delta, {bool input = false, bool output = false}) {
    final item = items[itemId];
    if (item == null) return;
    final chunk = output ? stripAnsi(redactSecrets(delta)) : redactSecrets(delta);
    if (input) {
      item.input = '${item.input ?? ''}$chunk';
    } else {
      item.text = '${item.text ?? ''}$chunk';
    }
  }

  void removeItem(String itemId) {
    items.remove(itemId);
    entries.removeWhere((entry) => entry is ItemEntry && entry.item.itemId == itemId);
  }

  // —— 线格式入口：snapshot / 实时帧 / 回放 ——

  void apply(dynamic raw, {DateTime? at}) {
    if (raw is! Map<String, dynamic>) return;
    final type = raw['type'];
    if (type is! String) return;
    switch (type) {
      case 'user-message':
        final origin = raw['origin'];
        addUserMessage(
          raw['text'] is String ? raw['text'] as String : '',
          attachments: AttachmentMeta.listFrom(raw['attachments']),
          origin: origin is String ? origin : null,
          originDetail: MessageOrigin.fromJson(raw['originDetail']),
        );
      case 'turn-start':
        startTurn();
      case 'turn-end':
        endTurn(TurnStatus.parse(raw['status']), usage: TurnUsage.fromDynamic(raw['usage']), at: at);
      case 'item-start':
        _applyItemStart(raw);
      case 'item-update':
        _patchItem(raw['itemId'], (raw['patch'] as Map<String, dynamic>?) ?? const {});
      case 'item-final':
        final patch = raw['patch'] is Map<String, dynamic>
            ? Map<String, dynamic>.from(raw['patch'] as Map<String, dynamic>)
            : <String, dynamic>{};
        patch['status'] ??= ItemStatus.done.name;
        final item = _patchItem(raw['itemId'], patch);
        if (item != null) item.finished = true;
      case 'item-delta':
        _applyDelta(raw);
    }
  }

  TimelineItem? _patchItem(dynamic itemId, Map<String, dynamic> patch) {
    if (itemId is! String) return null;
    final item = items[itemId];
    if (item == null) return null;
    for (final key in metaKeys) {
      if (patch[key] != null) item.patch(key, patch[key]);
    }
    if (patch['status'] != null) item.status = ItemStatus.parse(patch['status']);
    return item;
  }

  void _applyItemStart(Map<String, dynamic> event) {
    final itemId = event['itemId'];
    if (itemId is! String) return;
    _openItem(itemId, ItemKind.parse(event['kind']), ItemStatus.parse(event['status']), event);
  }

  void _openItem(String itemId, ItemKind kind, ItemStatus status, Map<String, dynamic> meta) {
    if (itemId.isEmpty) return;
    final item = TimelineItem(itemId: itemId, kind: kind, status: status);
    for (final key in metaKeys) {
      if (key != 'status' && meta[key] != null) item.patch(key, meta[key]);
    }
    if (kind == ItemKind.assistant || kind == ItemKind.reasoning) {
      item.text ??= '';
    }
    if (kind == ItemKind.notice || kind == ItemKind.error) {
      item.text ??= '';
      item.finished = true;
    }
    items[item.itemId] = item;
    entries.add(ItemEntry(item));
  }

  void _applyDelta(Map<String, dynamic> event) {
    final itemId = event['itemId'];
    if (itemId is! String) return;
    appendDelta(
      itemId,
      event['delta'] is String ? event['delta'] as String : '',
      input: event['field'] == 'input',
      output: event['field'] == 'output',
    );
  }

  // 未 final 的条目视为中断：approval/question 记 cancelled，其余记 interrupted
  // turnLive：服务端回合仍在跑，未收尾的条目（进行中的工具/回复、待应答的审批/提问）只是还没结束，
  // 保持原状等实时帧的 item-final
  void finalize({bool turnLive = false}) {
    for (final item in items.values) {
      if (item.finished || turnLive) continue;
      item.finished = true;
      if (item.kind.isRequest) {
        if (item.status == ItemStatus.pending) item.status = ItemStatus.cancelled;
      } else {
        item.status = ItemStatus.interrupted;
      }
    }
    if (_turn == ConversationStatus.running && !turnLive) _turn = ConversationStatus.idle;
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
