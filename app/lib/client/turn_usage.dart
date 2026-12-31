// 回合统计：镜像 server TurnUsage（turn-end.usage），只带数值；展示文案在 state/usage_labels.dart
class TurnUsage {
  const TurnUsage({
    this.durationMs,
    this.inputTokens,
    this.outputTokens,
    this.cacheReadTokens,
    this.cacheCreationTokens,
    this.costUsd,
  });

  factory TurnUsage.fromJson(Map<String, dynamic> json) => TurnUsage(
    durationMs: _int(json['durationMs']),
    inputTokens: _int(json['inputTokens']),
    outputTokens: _int(json['outputTokens']),
    cacheReadTokens: _int(json['cacheReadTokens']),
    cacheCreationTokens: _int(json['cacheCreationTokens']),
    costUsd: json['costUsd'] is num ? (json['costUsd'] as num).toDouble() : null,
  );

  static TurnUsage? fromDynamic(dynamic raw) => raw is Map<String, dynamic> ? TurnUsage.fromJson(raw) : null;

  static int? _int(dynamic raw) => raw is num && raw >= 0 ? raw.round() : null;

  final int? durationMs;
  final int? inputTokens;
  final int? outputTokens;
  final int? cacheReadTokens;
  final int? cacheCreationTokens;
  final double? costUsd;

  // 四维互斥：非缓存输入 / 输出 / 缓存读 / 缓存写
  int get totalTokens => (inputTokens ?? 0) + (outputTokens ?? 0) + (cacheReadTokens ?? 0) + (cacheCreationTokens ?? 0);

  // 缓存命中率：缓存读占提示侧（输入 + 缓存读 + 缓存写）的比例；缺缓存读或分母为 0 时无意义
  int? get cacheHitPercent {
    final read = cacheReadTokens;
    if (read == null) return null;
    final prompt = (inputTokens ?? 0) + read + (cacheCreationTokens ?? 0);
    return prompt == 0 ? null : (read / prompt * 100).round();
  }
}
