import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'api.dart';
import 'native_http_config.dart';

// 原生（macOS 桌面 / VM）实现：连桌面壳在本机拉起的 loopback 服务，带 token 头、不走系统代理。
// 未调用 configureNativeHttp 时保持抛 UnsupportedError（与原有单测隔离语义一致）。

Future<Map<String, dynamic>> getJson(String path) => _request('GET', resolveNativeUri(path), null);

Future<Map<String, dynamic>> postJson(String path, Map<String, dynamic> body) =>
    _request('POST', resolveNativeUri(path), body);

String absoluteApiUrl(String path) {
  final base = nativeHttpConfig.baseUri;
  if (base == null || path.startsWith('http://') || path.startsWith('https://')) return path;
  return base.resolve(path).toString();
}

Map<String, String>? apiImageHeaders() => nativeTokenHeaders();

Future<Map<String, dynamic>> _request(String method, Uri uri, Map<String, dynamic>? body) async {
  final client = nativeHttpConfig.newClient();
  try {
    final request = await client.openUrl(method, uri);
    request.headers.set(HttpHeaders.contentTypeHeader, 'application/json');
    final token = nativeTokenHeaders();
    if (token != null) token.forEach(request.headers.set);
    if (body != null) {
      final bytes = utf8.encode(jsonEncode(body));
      request.headers.contentLength = bytes.length;
      request.add(bytes);
    }
    final response = await request.close().timeout(const Duration(seconds: 60));
    final text = await response.transform(utf8.decoder).join().timeout(const Duration(seconds: 60));
    final Map<String, dynamic> map;
    try {
      map = jsonDecode(text) as Map<String, dynamic>;
    } on FormatException {
      throw ApiException(response.statusCode, '响应不是合法 JSON');
    }
    if (map['ok'] == false) {
      throw ApiException(response.statusCode, (map['error'] as String?) ?? '请求失败（HTTP ${response.statusCode}）');
    }
    return map;
  } on ApiException {
    rethrow;
  } catch (error) {
    throw ApiException(0, '请求失败：$error');
  } finally {
    client.close(force: true);
  }
}
