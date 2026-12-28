// 回合统计：镜像 server TurnUsage（turn-end.usage），只做格式化展示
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

  // 输出速率（tokens/秒）：只有输出与时长都在时才有意义
  String? formatOutputRate() {
    final output = outputTokens;
    final ms = durationMs;
    if (output == null || ms == null || ms <= 0) return null;
    final rate = output / (ms / 1000);
    return rate >= 100 ? rate.round().toString() : rate.toStringAsFixed(1);
  }

  String formatTokens() => _formatCount(totalTokens);

  String formatDuration() => _formatDuration(durationMs);

  // 脚注文案：时长 · N 步 · tokens
  String formatSummary(int toolCount) => [
    if (durationMs != null) formatDuration(),
    '$toolCount 步',
    if (totalTokens > 0) '${formatTokens()} tokens',
  ].join(' · ');

  String? formatCost() => costUsd == null ? null : '\$${_trimZeros(costUsd!.toStringAsFixed(4))}';

  // tooltip 四维拆分 + 费用
  String describe() => [
    if (durationMs != null) '时长 ${formatDuration()}',
    if (inputTokens != null) '输入 $inputTokens',
    if (outputTokens != null) '输出 $outputTokens',
    if (cacheReadTokens != null) '缓存读 $cacheReadTokens',
    if (cacheCreationTokens != null) '缓存写 $cacheCreationTokens',
    if (formatCost() case final cost?) '费用 $cost',
  ].join(' · ');

  static String _formatCount(int count) {
    if (count >= 1000000) return '${_trimZeros((count / 1000000).toStringAsFixed(2))}M';
    if (count >= 1000) return '${_trimZeros((count / 1000).toStringAsFixed(1))}k';
    return '$count';
  }

  static String _formatDuration(int? ms) {
    if (ms == null) return '';
    final seconds = (ms / 1000).round();
    if (seconds < 1) return '不到 1 秒';
    if (seconds < 60) return '$seconds 秒';
    final rest = seconds % 60;
    final minutes = seconds ~/ 60;
    return rest == 0 ? '$minutes 分' : '$minutes 分 $rest 秒';
  }

  static String _trimZeros(String value) {
    if (!value.contains('.')) return value;
    return value.replaceFirst(RegExp(r'\.?0+$'), '');
  }
}
