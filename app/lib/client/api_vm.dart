// VM 单测不触网：页面测试一律用 Riverpod 覆盖 provider，走到这里说明测错了层
Never _unsupported() => throw UnsupportedError('HTTP 仅 Web 平台可用');

Future<Map<String, dynamic>> getJson(String path) => _unsupported();

Future<Map<String, dynamic>> postJson(String path, Map<String, dynamic> body) => _unsupported();
