import 'package:flutter_test/flutter_test.dart';

import 'package:fleet/client/turn_usage.dart';
import 'package:fleet/state/usage_labels.dart';

void main() {
  group('TurnUsage', () {
    test('fromJson 只接受数字字段，缺失/非法省略', () {
      final usage = TurnUsage.fromJson({
        'durationMs': 104000,
        'inputTokens': 10000,
        'outputTokens': 2000,
        'cacheReadTokens': 300,
        'cacheCreationTokens': 45,
        'costUsd': 0.1234,
      });
      expect(usage.totalTokens, 12345);
      expect(usage.formatTokens(), '12.3k');
      expect(usage.formatDuration(), '1 分 44 秒');
      expect(usage.formatSummary(3), '1 分 44 秒 · 3 步 · 12.3k tokens');
      expect(usage.describe(), '时长 1 分 44 秒 · 输入 10000 · 输出 2000 · 缓存读 300 · 缓存写 45 · 费用 \$0.1234');
      expect(usage.cacheHitPercent, 3);
      expect(usage.formatOutputRate(), '19.2');

      final sparse = TurnUsage.fromJson({'durationMs': 'x', 'outputTokens': -3, 'costUsd': 1});
      expect(sparse.durationMs, isNull);
      expect(sparse.outputTokens, isNull);
      expect(sparse.costUsd, 1.0);
      expect(sparse.totalTokens, 0);
      expect(sparse.formatSummary(0), '0 步');
      expect(sparse.describe(), '费用 \$1');
      expect(sparse.cacheHitPercent, isNull);
      expect(sparse.formatOutputRate(), isNull);
      expect(TurnUsage.fromDynamic(null), isNull);
      expect(TurnUsage.fromDynamic('junk'), isNull);
    });

    test('缓存命中率与输出速率：缺字段或分母为 0 时无意义', () {
      expect(const TurnUsage(cacheReadTokens: 90, inputTokens: 10).cacheHitPercent, 90);
      expect(const TurnUsage(cacheReadTokens: 0).cacheHitPercent, isNull);
      expect(const TurnUsage(inputTokens: 10).cacheHitPercent, isNull);
      expect(const TurnUsage(durationMs: 1000, outputTokens: 250).formatOutputRate(), '250');
      expect(const TurnUsage(durationMs: 1000, outputTokens: 5).formatOutputRate(), '5.0');
      expect(const TurnUsage(durationMs: 0, outputTokens: 5).formatOutputRate(), isNull);
      expect(const TurnUsage(outputTokens: 5).formatOutputRate(), isNull);
    });

    test('数字与时长格式化', () {
      String tokens(int count) => TurnUsage(inputTokens: count).formatTokens();
      String duration(int ms) => TurnUsage(durationMs: ms).formatDuration();
      expect(tokens(999), '999');
      expect(tokens(1000), '1k');
      expect(tokens(1210000), '1.21M');
      expect(tokens(1000000), '1M');
      expect(duration(400), '不到 1 秒');
      expect(duration(12000), '12 秒');
      expect(duration(120000), '2 分');
      expect(duration(104000), '1 分 44 秒');
    });
  });
}
