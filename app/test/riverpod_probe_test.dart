import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

class TagCounter extends Notifier<int> {
  TagCounter(this.tag);

  final String tag;

  @override
  int build() => tag.length;

  void inc() => state = state + 1;
}

final tagCounterProvider = NotifierProvider.family<TagCounter, int, String>(TagCounter.new);

void main() {
  test('Riverpod 3 family：参数经构造函数注入，实例互相独立', () {
    final container = ProviderContainer();
    addTearDown(container.dispose);
    expect(container.read(tagCounterProvider('ab')), 2);
    expect(container.read(tagCounterProvider('abc')), 3);
    container.read(tagCounterProvider('ab').notifier).inc();
    expect(container.read(tagCounterProvider('ab')), 3);
    expect(container.read(tagCounterProvider('abc')), 3);
    expect(container.read(tagCounterProvider('ab').notifier).tag, 'ab');
  });
}
