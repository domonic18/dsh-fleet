import 'dart:ui' show Brightness;

import 'package:flutter/painting.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fleet/ui/common/highlight_lang.dart';

Iterable<TextSpan> _spans(TextSpan root) sync* {
  yield root;
  for (final child in root.children ?? const <InlineSpan>[]) {
    if (child is TextSpan) yield* _spans(child);
  }
}

void main() {
  group('resolveLanguage', () {
    test('大小写与前置点归一', () {
      expect(resolveLanguage('Dart'), 'dart');
      expect(resolveLanguage('.dart'), 'dart');
      expect(resolveLanguage(' TS '), 'ts');
    });

    test('模式自带别名与补充别名都可用', () {
      expect(resolveLanguage('js'), 'js');
      expect(resolveLanguage('yml'), 'yml');
      expect(resolveLanguage('html'), 'html');
      expect(resolveLanguage('zsh'), 'zsh');
      expect(resolveLanguage('node'), 'node');
      expect(resolveLanguage('jsonc'), 'jsonc');
    });

    test('未知或空返回 null', () {
      expect(resolveLanguage('brainfuck'), isNull);
      expect(resolveLanguage(null), isNull);
      expect(resolveLanguage('  '), isNull);
    });
  });

  test('highlightCode 对已知语言产出着色 span', () {
    final span = highlightCode('final x = 1;', 'dart', brightness: Brightness.dark);
    final colored = _spans(span).where((s) => s.style?.color != null).toList();
    expect(colored, isNotEmpty);
  });

  test('highlightCode 对补充别名也能着色', () {
    final span = highlightCode('echo hi', 'zsh', brightness: Brightness.light);
    expect(_spans(span).any((s) => s.style?.color != null), isTrue);
  });
}
