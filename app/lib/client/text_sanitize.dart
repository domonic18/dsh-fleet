// 时间线投影入口的文本清洗：秘钥打码、终端控制序列剥除。纯 Dart，投影层（state/timeline_item.dart）与 DTO 共用。
// 只处理「显示与导出」：落库的原始转录不动，用户消息也不动（失败回合要原样重发）。

const _mask = '****';

// 已知前缀的凭据：前缀留着便于辨认，其余打码
final _credentialPatterns = <RegExp>[
  RegExp(r'\b(sk-)[A-Za-z0-9_-]{20,}'),
  RegExp(r'\b(gh[pousr]_|github_pat_)[A-Za-z0-9_]{20,}'),
  RegExp(r'\b(AKIA)[0-9A-Z]{16}\b'),
  RegExp(r'\b(xox[abprs]-)[A-Za-z0-9-]{10,}'),
  RegExp(r'\b(AIza)[A-Za-z0-9_-]{30,}'),
  RegExp(r'\b(eyJ)[A-Za-z0-9_-]{10,}\.[A-Za-z0-9_-]{10,}\.[A-Za-z0-9_-]{10,}'),
  RegExp(r'(bearer\s+)[A-Za-z0-9._~+/=-]{20,}', caseSensitive: false),
];

final _privateKey = RegExp(r'(-----BEGIN [A-Z ]*PRIVATE KEY-----)[\s\S]*?(-----END [A-Z ]*PRIVATE KEY-----)');

// 键名带凭据语义的赋值：值里同时有字母和数字才打码（`token = await getToken()` 这类代码照常显示）；
// 键名在关键字后必须到头（`tokenizer`、`TOKEN_EXPIRY` 不算）
final _assignment = RegExp(
  r"""([A-Za-z0-9_.-]*(?:api[_-]?key|secret[_-]?key|access[_-]?key|client[_-]?secret|api[_-]?token|access[_-]?token|secret|token|password|passwd)(?![A-Za-z0-9])["']?\s*[:=]\s*["']?)([^\s"',;]{8,})(["']?)""",
  caseSensitive: false,
);
final _hasLetter = RegExp('[A-Za-z]');
final _hasDigit = RegExp(r'\d');

/// 把文本里认得出的凭据换成 `****`
String redactSecrets(String text) {
  if (text.length < 8) return text;
  var result = text;
  for (final pattern in _credentialPatterns) {
    result = result.replaceAllMapped(pattern, (match) => '${match.group(1)}$_mask');
  }
  // 替身保持单行：原文若是 JSON 字符串里的转义换行，换成真换行会把字符串截断
  result = result.replaceAllMapped(_privateKey, (match) => '${match.group(1)} $_mask ${match.group(2)}');
  return result.replaceAllMapped(_assignment, (match) {
    final value = match.group(2)!;
    return _hasLetter.hasMatch(value) && _hasDigit.hasMatch(value)
        ? '${match.group(1)}$_mask${match.group(3)}'
        : match.group(0)!;
  });
}

/// 递归打码（JSON 导出用）：Map / List 里的字符串逐个处理，其余原样
dynamic redactDeep(dynamic value) => switch (value) {
  String text => redactSecrets(text),
  List<dynamic> list => [for (final item in list) redactDeep(item)],
  Map<dynamic, dynamic> map => {for (final entry in map.entries) entry.key: redactDeep(entry.value)},
  _ => value,
};

// CSI 颜色 / 光标控制、OSC 标题序列、其余双字符转义；OSC 必须带终止符，截断的输出不至于被整段吞掉
final _ansiEscapes = RegExp(r'\x1B(?:\[[0-?]*[ -/]*[@-~]|\][^\x07\x1B]*(?:\x07|\x1B\\)|[@-Z\\-_])');

/// 剥掉终端控制序列（工具输出里常见，原样显示就是乱码）
String stripAnsi(String text) => text.contains('\x1B') ? text.replaceAll(_ansiEscapes, '') : text;
