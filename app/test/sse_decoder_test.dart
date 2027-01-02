import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';

import 'package:fleet/client/sse_decoder.dart';

void main() {
  group('SseDecoder', () {
    test('单 chunk 多帧 + 心跳注释行丢弃', () {
      final decoder = SseDecoder();
      final bytes = Uint8List.fromList(
        utf8.encode('data: {"kind":"a","n":1}\n\n: ping\n\ndata: {"kind":"b","n":2}\n\n'),
      );
      final frames = decoder.push(bytes);
      expect(frames, [
        {'kind': 'a', 'n': 1},
        {'kind': 'b', 'n': 2},
      ]);
    });

    test('字节流把多字节汉字切成两半也能正确解码', () {
      final decoder = SseDecoder();
      final bytes = Uint8List.fromList(utf8.encode('data: {"kind":"event","text":"你好"}\n\n'));
      // “你”= E4 BD A0：在首字节后切开
      final cut = bytes.indexOf(0xE4) + 1;
      expect(decoder.push(Uint8List.sublistView(bytes, 0, cut)), isEmpty);
      final frames = decoder.push(Uint8List.sublistView(bytes, cut));
      expect(frames, [
        {'kind': 'event', 'text': '你好'},
      ]);
    });

    test('JSON 被分块截断时缓冲到 \\n\\n 才出帧', () {
      final decoder = SseDecoder();
      final text = 'data: {"kind":"snapshot","turn":"idle"}\n\n';
      final bytes = Uint8List.fromList(utf8.encode(text));
      final first = decoder.push(Uint8List.sublistView(bytes, 0, 20));
      expect(first, isEmpty);
      final second = decoder.push(Uint8List.sublistView(bytes, 20));
      expect(second, [
        {'kind': 'snapshot', 'turn': 'idle'},
      ]);
    });

    test('解不出对象的坏行丢弃，不影响前后帧', () {
      final decoder = SseDecoder();
      final bytes = Uint8List.fromList(
        utf8.encode('data: {"n":1}\n\ndata: {坏 json\n\ndata: [1,2]\n\ndata: {"n":2}\n\n'),
      );
      expect(decoder.push(bytes), [
        {'n': 1},
        {'n': 2},
      ]);
    });

    test('连续多帧跨三个 chunk 且尾部留半帧', () {
      final decoder = SseDecoder();
      final text = 'data: {"n":1}\n\ndata: {"n":2}\n\ndata: {"n":3}\n\ndata: {"n":';
      final bytes = Uint8List.fromList(utf8.encode(text));
      final all = <Map<String, dynamic>>[];
      for (var offset = 0; offset < bytes.length; offset += 7) {
        final end = offset + 7 < bytes.length ? offset + 7 : bytes.length;
        all.addAll(decoder.push(Uint8List.sublistView(bytes, offset, end)));
      }
      expect(all, [
        {'n': 1},
        {'n': 2},
        {'n': 3},
      ]);
    });
  });
}
