import '../client/dto_dsh.dart';
import 'timeline.dart';

// 队列里尚未被回合消费的用户消息（宿主 inbox：next-turn / next-step）
class DshQueuedItem {
  const DshQueuedItem({required this.id, required this.text});

  final String id;
  final String text;
}

class DshProjection {
  const DshProjection({
    required this.entries,
    required this.running,
    this.title,
    this.modelRef,
    this.permissionPreset,
    this.workingDirectory,
    this.createdAtMs,
    this.updatedAtMs,
    this.queue = const [],
  });

  final List<TimelineEntry> entries;
  final bool running;
  final String? title;
  final DshModelRef? modelRef;
  final String? permissionPreset;
  final String? workingDirectory;
  final int? createdAtMs;
  final int? updatedAtMs;
  final List<DshQueuedItem> queue;
}
