import '../client/turn_usage.dart';

/// 回合统计的展示文案（DTO 只带数值）
extension TurnUsageLabels on TurnUsage {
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
