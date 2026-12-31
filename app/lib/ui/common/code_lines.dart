import 'dart:ui' show Brightness;

import 'package:flutter/painting.dart';

import 'highlight_lang.dart';

typedef CodeSpan = ({String text, TextStyle? style});

/// 文本按行拆成带样式的片段：逐行建块才能懒加载大文件。
/// 有对应语言且不超限时整篇高亮后再切行——多行语法（注释、字符串、模板）要靠上下文才认得出来
List<List<CodeSpan>> codeLines(String code, String? language, {required Brightness brightness}) {
  final spans = language != null && code.length <= highlightCharLimit
      ? _flatten(highlightCode(code, language, brightness: brightness), null)
      : [(text: code, style: null)];
  final lines = <List<CodeSpan>>[[]];
  for (final span in spans) {
    final parts = span.text.split('\n');
    for (final (index, part) in parts.indexed) {
      if (index > 0) lines.add([]);
      if (part.isNotEmpty) lines.last.add((text: part, style: span.style));
    }
  }
  return lines;
}

List<CodeSpan> _flatten(TextSpan span, TextStyle? inherited) {
  final style = span.style ?? inherited;
  final spans = <CodeSpan>[];
  final text = span.text;
  if (text != null && text.isNotEmpty) spans.add((text: text, style: style));
  final children = span.children;
  if (children != null) {
    for (final child in children) {
      if (child is TextSpan) {
        spans.addAll(_flatten(child, style));
      } else {
        spans.add((text: child.toPlainText(), style: style));
      }
    }
  }
  return spans;
}
