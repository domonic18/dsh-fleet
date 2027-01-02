/// 解码后的 JSON 值相等：Map 不看键序、List 看顺序。给「响应没变就不重建」的比对用
bool jsonEquals(Object? a, Object? b) {
  if (identical(a, b)) return true;
  return switch ((a, b)) {
    (Map a, Map b) when a.length == b.length => a.entries.every(
      (entry) => b.containsKey(entry.key) && jsonEquals(entry.value, b[entry.key]),
    ),
    (List a, List b) when a.length == b.length => _sameItems(a, b),
    _ => a == b,
  };
}

bool _sameItems(List<Object?> a, List<Object?> b) {
  for (var index = 0; index < a.length; index++) {
    if (!jsonEquals(a[index], b[index])) return false;
  }
  return true;
}
