import 'package:fleet/state/dsh_timeline.dart';
import 'package:fleet/state/timeline.dart';

Map<String, dynamic> dshEvent(String type, {int seq = 0, int time = 0, Map<String, dynamic> data = const {}}) => {
  'type': 'event',
  'event': {'type': type, 'seq': seq, 'time': time, 'data': data},
};

List<TimelineItem> dshItems(DshTimeline timeline, ItemKind kind) => timeline.projection.entries
    .whereType<ItemEntry>()
    .map((entry) => entry.item)
    .where((item) => item.kind == kind)
    .toList();
