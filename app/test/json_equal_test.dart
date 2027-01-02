import 'package:fleet/client/json_equal.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('Map 不看键序，List 看顺序，嵌套逐层比较', () {
    expect(
      jsonEquals(
        {
          'a': 1,
          'b': [
            1,
            {'c': null},
          ],
        },
        {
          'b': [
            1,
            {'c': null},
          ],
          'a': 1,
        },
      ),
      isTrue,
    );
    expect(jsonEquals({'a': 1}, {'a': 1, 'b': 2}), isFalse);
    expect(jsonEquals([1, 2], [2, 1]), isFalse);
    expect(jsonEquals([1, 2], [1, 2, 3]), isFalse);
    expect(jsonEquals({'a': 1}, {'a': '1'}), isFalse);
    expect(jsonEquals({'a': 1.0}, {'a': 1}), isTrue);
    expect(jsonEquals(null, null), isTrue);
    expect(jsonEquals(null, {'a': 1}), isFalse);
  });
}
