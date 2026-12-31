import 'package:fleet/ui/agents/model_labels.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('modelDisplayName：去 vendor 前缀与 -YYYYMMDD 日期后缀', () {
    expect(modelDisplayName('claude-opus-4-7'), 'claude-opus-4-7');
    expect(modelDisplayName('anthropic/claude-opus-4-7'), 'claude-opus-4-7');
    expect(modelDisplayName('gpt-5-codex-20251101'), 'gpt-5-codex');
    expect(modelDisplayName('opus'), 'opus');
  });

  test('isDefaultModelAlias：只认英文 default（忽略大小写与空白）', () {
    expect(isDefaultModelAlias('default'), isTrue);
    expect(isDefaultModelAlias(' Default '), isTrue);
    expect(isDefaultModelAlias('default-m'), isFalse);
    expect(isDefaultModelAlias('默认'), isFalse);
  });
}
