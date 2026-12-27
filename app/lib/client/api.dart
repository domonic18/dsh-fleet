import 'dart:convert';
import 'dart:js_interop';
import 'package:web/web.dart' as web;

class ApiException implements Exception {
  const ApiException(this.status, this.message);

  final int status;
  final String message;

  @override
  String toString() => 'ApiException($status)：$message';
}

Future<Map<String, dynamic>> getJson(String path) => _request('GET', path, null);

Future<Map<String, dynamic>> postJson(String path, Map<String, dynamic> body) => _request('POST', path, body);

final _jsonHeaders = web.Headers()..append('content-type', 'application/json');

// 信封解包：ok===false 一律抛 ApiException（fail() 的 4xx/5xx 同信封；state/snapshot 等成功响应不带 ok 字段）
Future<Map<String, dynamic>> _request(String method, String path, Map<String, dynamic>? body) async {
  final web.Response response;
  try {
    response = await web.window
        .fetch(
          path.toJS,
          web.RequestInit(
            method: method,
            headers: _jsonHeaders,
            body: body == null ? null : jsonEncode(body).toJS,
          ),
        )
        .toDart;
  } catch (error) {
    throw ApiException(0, '请求失败：$error');
  }
  final text = (await response.text().toDart).toDart;
  final Map<String, dynamic> map;
  try {
    map = jsonDecode(text) as Map<String, dynamic>;
  } on FormatException {
    throw ApiException(response.status, '响应不是合法 JSON');
  }
  if (map['ok'] == false) {
    throw ApiException(response.status, (map['error'] as String?) ?? '请求失败（HTTP ${response.status}）');
  }
  return map;
}
