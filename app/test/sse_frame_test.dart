import 'package:fleet/client/api.dart';
import 'package:fleet/client/sse.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('deliverFrame', () {
    final frame = <String, dynamic>{'kind': 'notice', 'text': '提示'};

    test('处理器正常返回时帧原样送达、结果为 null', () {
      Map<String, dynamic>? got;
      expect(deliverFrame((received) => got = received, frame), isNull);
      expect(got, same(frame));
    });

    test('处理器抛错不外抛，转成带原因的 ApiException', () {
      Object? escaped;
      ApiException? failure;
      try {
        failure = deliverFrame((_) => throw StateError('帧形状不符'), frame);
      } catch (error) {
        escaped = error;
      }
      expect(escaped, isNull);
      expect(failure, isA<ApiException>());
      expect(failure!.message, contains('事件帧处理失败'));
      expect(failure.message, contains('帧形状不符'));
    });
  });
}
