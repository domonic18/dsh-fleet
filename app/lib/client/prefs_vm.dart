// VM 单测用内存表：同进程内读写一致，重启即失（测试不依赖跨进程持久化）
final Map<String, String> _store = {};

String? readPref(String key) => _store[key];

void writePref(String key, String value) => _store[key] = value;
