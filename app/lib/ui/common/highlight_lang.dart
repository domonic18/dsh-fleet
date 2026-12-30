import 'dart:ui' show Brightness;

import 'package:flutter/painting.dart';
import 'package:re_highlight/languages/bash.dart';
import 'package:re_highlight/languages/c.dart';
import 'package:re_highlight/languages/cpp.dart';
import 'package:re_highlight/languages/csharp.dart';
import 'package:re_highlight/languages/css.dart';
import 'package:re_highlight/languages/dart.dart';
import 'package:re_highlight/languages/diff.dart';
import 'package:re_highlight/languages/dockerfile.dart';
import 'package:re_highlight/languages/go.dart';
import 'package:re_highlight/languages/ini.dart';
import 'package:re_highlight/languages/java.dart';
import 'package:re_highlight/languages/javascript.dart';
import 'package:re_highlight/languages/json.dart';
import 'package:re_highlight/languages/kotlin.dart';
import 'package:re_highlight/languages/markdown.dart';
import 'package:re_highlight/languages/php.dart';
import 'package:re_highlight/languages/python.dart';
import 'package:re_highlight/languages/ruby.dart';
import 'package:re_highlight/languages/rust.dart';
import 'package:re_highlight/languages/sql.dart';
import 'package:re_highlight/languages/swift.dart';
import 'package:re_highlight/languages/typescript.dart';
import 'package:re_highlight/languages/xml.dart';
import 'package:re_highlight/languages/yaml.dart';
import 'package:re_highlight/re_highlight.dart';
import 'package:re_highlight/styles/github-dark.dart' as dark;
import 'package:re_highlight/styles/github.dart' as light;

// 高亮上限：超长代码同步高亮会卡 UI，超出按纯文本渲染
const int highlightCharLimit = 20000;

final _languages = {
  'bash': langBash,
  'c': langC,
  'cpp': langCpp,
  'csharp': langCsharp,
  'css': langCss,
  'dart': langDart,
  'diff': langDiff,
  'dockerfile': langDockerfile,
  'go': langGo,
  'ini': langIni,
  'java': langJava,
  'javascript': langJavascript,
  'json': langJson,
  'kotlin': langKotlin,
  'markdown': langMarkdown,
  'php': langPhp,
  'python': langPython,
  'ruby': langRuby,
  'rust': langRust,
  'sql': langSql,
  'swift': langSwift,
  'typescript': langTypescript,
  'xml': langXml,
  'yaml': langYaml,
};

const _extraAliases = {
  'bash': ['zsh', 'shell', 'console'],
  'javascript': ['node'],
  'json': ['jsonc'],
};

final _extraAliasTargets = {
  for (final MapEntry(key: target, value: aliases) in _extraAliases.entries)
    for (final alias in aliases) alias: target,
};

final Set<String> _known = {
  ..._languages.keys,
  for (final Mode mode in _languages.values) ...?mode.aliases,
  ..._extraAliasTargets.keys,
};

// registerAliases 只接受「别名列表→一个目标语言」，逐条注册
Highlight _createHighlighter() {
  final highlighter = Highlight()..registerLanguages(_languages);
  for (final entry in _extraAliases.entries) {
    highlighter.registerAliases(entry.value, entry.key);
  }
  return highlighter;
}

final _highlighter = _createHighlighter();

// 主题自带 root 背景，会盖掉气泡底色，去掉后只按 token 上色
final Map<String, TextStyle> _lightTheme = {...light.githubTheme}..remove('root');
final Map<String, TextStyle> _darkTheme = {...dark.githubDarkTheme}..remove('root');

/// 围栏语言标签 → 已注册的 highlight 语言名；未知/null 返回 null（按纯文本渲染）
String? resolveLanguage(String? name) {
  if (name == null) return null;
  var lang = name.trim().toLowerCase();
  if (lang.startsWith('.')) lang = lang.substring(1);
  return _known.contains(lang) ? lang : null;
}

const _languageByExt = {
  'js': 'javascript',
  'jsx': 'javascript',
  'mjs': 'javascript',
  'cjs': 'javascript',
  'ts': 'typescript',
  'tsx': 'typescript',
  'py': 'python',
  'rb': 'ruby',
  'rs': 'rust',
  'kt': 'kotlin',
  'kts': 'kotlin',
  'cc': 'cpp',
  'cxx': 'cpp',
  'hpp': 'cpp',
  'htm': 'xml',
  'vue': 'xml',
  'svg': 'xml',
  'jsonc': 'json',
  'toml': 'ini',
  'conf': 'ini',
  'cfg': 'ini',
  'env': 'ini',
  'zsh': 'bash',
  'fish': 'bash',
  'patch': 'diff',
};

/// 文件名 → 高亮语言：按扩展名（Dockerfile 按文件名）；没有对应语言返回 null（按纯文本渲染）
String? languageForFile(String name) {
  final lower = name.toLowerCase();
  if (lower == 'dockerfile' || lower.endsWith('.dockerfile')) return 'dockerfile';
  final dot = lower.lastIndexOf('.');
  if (dot < 0) return null;
  final ext = lower.substring(dot + 1);
  return resolveLanguage(_languageByExt[ext] ?? ext);
}

TextSpan highlightCode(String code, String language, {required Brightness brightness}) {
  final theme = brightness == Brightness.dark ? _darkTheme : _lightTheme;
  final renderer = TextSpanRenderer(const TextStyle(fontFamily: 'monospace'), theme);
  _highlighter.highlight(code: code, language: language).render(renderer);
  return renderer.span ?? TextSpan(text: code);
}
