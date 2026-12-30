import 'dart:convert';
import 'dart:typed_data';

class _ChunkSink implements Sink<String> {
  final chunks = <String>[];

  @override
  void add(String data) => chunks.add(data);

  @override
  void close() {}
}

// SSE 解码：chunked UTF-8 防“你”这类多字节字符被网络分块截断；注释行（心跳）直接丢弃
class SseDecoder {
  final _text = _ChunkSink();
  late final _utf8 = utf8.decoder.startChunkedConversion(_text);
  String _buffer = '';

  List<Map<String, dynamic>> push(Uint8List bytes) {
    _utf8.add(bytes);
    _buffer += _text.chunks.join();
    _text.chunks.clear();
    final frames = <Map<String, dynamic>>[];
    while (true) {
      final index = _buffer.indexOf('\n\n');
      if (index < 0) break;
      final block = _buffer.substring(0, index);
      _buffer = _buffer.substring(index + 2);
      for (final line in block.split('\n')) {
        if (!line.startsWith('data: ')) continue;
        // 解不出对象的坏行直接丢：为它断流重连没有意义，帧边界按空行切、不受影响
        final Object? decoded;
        try {
          decoded = jsonDecode(line.substring(6));
        } on FormatException {
          break;
        }
        if (decoded is Map<String, dynamic>) frames.add(decoded);
        break;
      }
    }
    return frames;
  }
}
