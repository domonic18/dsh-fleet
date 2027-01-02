import 'dart:convert';
import 'dart:io';

import 'package:fleet/client/api.dart';
import 'package:fleet/client/native_http_config.dart';
import 'package:fleet/client/sse.dart' show SseStatus;
import 'package:fleet/client/sse_vm.dart' as native_sse;
import 'package:flutter_test/flutter_test.dart';

void main() {
  late HttpServer server;
  Uri baseUri = Uri.parse('http://127.0.0.1:1/');

  setUp(() async {
    server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    baseUri = Uri.parse('http://127.0.0.1:${server.port}/');
    server.listen((request) async {
      if (request.uri.path == '/api/agents/state' && request.method == 'GET') {
        request.response.headers.contentType = ContentType.json;
        request.response.write(jsonEncode({'ok': true, 'token': request.headers.value('x-fleet-token')}));
      } else if (request.uri.path == '/api/agents/conversation/rename' && request.method == 'POST') {
        final body = await utf8.decoder.bind(request).join();
        request.response.statusCode = 200;
        request.response.headers.contentType = ContentType.json;
        request.response.write(jsonEncode({'echo': jsonDecode(body)}));
      } else if (request.uri.path == '/api/denied') {
        request.response.statusCode = 403;
        request.response.headers.contentType = ContentType.json;
        request.response.write(jsonEncode({'ok': false, 'error': '提权模式禁止'}));
      } else if (request.uri.path == '/api/bad-json') {
        request.response.statusCode = 502;
        request.response.write('bad gateway');
      } else if (request.uri.path == '/sse/ok') {
        request.response.statusCode = 200;
        request.response.headers.contentType = ContentType.parse('text/event-stream');
        request.response.write('data: {"kind":"snapshot","n":1}\n\ndata: {"kind":"event","n":2}\n\n');
        await request.response.flush();
        // 不关流，由测试主动 stop() 验证停止
      } else if (request.uri.path == '/sse/gone') {
        request.response.statusCode = 404;
        request.response.write(jsonEncode({'ok': false, 'error': '对话不存在'}));
      } else {
        request.response.statusCode = 404;
        request.response.write(jsonEncode({'ok': false, 'error': 'not found'}));
      }
      await request.response.close();
    });
  });

  tearDown(() async {
    resetNativeHttp();
    await server.close(force: true);
  });

  group('原生 HTTP（api_vm）', () {
    test('未 configureNativeHttp 时保持单测隔离的 UnsupportedError', () {
      expect(() => getJson('/api/agents/state'), throwsA(isA<UnsupportedError>()));
    });

    test('getJson / postJson 带 token 头与 JSON body，并解包 ok:false 信封', () async {
      configureNativeHttp(baseUri: baseUri, token: 'tok-123');
      final state = await getJson('/api/agents/state');
      expect(state['token'], 'tok-123');

      final posted = await postJson('/api/agents/conversation/rename', {'title': '桌面端'});
      expect((posted['echo'] as Map<String, dynamic>)['title'], '桌面端');

      expect(
        () => getJson('/api/denied'),
        throwsA(
          isA<ApiException>().having((e) => e.status, 'status', 403).having((e) => e.message, 'message', '提权模式禁止'),
        ),
      );
      expect(() => getJson('/api/bad-json'), throwsA(isA<ApiException>().having((e) => e.status, 'status', 502)));
      expect(absoluteApiUrl('/api/x'), '${baseUri}api/x');
      expect(apiImageHeaders(), {'x-fleet-token': 'tok-123'});
    });
  });

  group('原生 SSE（sse_vm）', () {
    test('连接 200 流并按行解析快照/事件帧，stop 后不再回调', () async {
      configureNativeHttp(baseUri: baseUri, token: 'tok');
      final frames = <Map<String, dynamic>>[];
      final statuses = <SseStatus>[];
      late native_sse.SseClient client;
      client = native_sse.SseClient(
        path: '/sse/ok',
        onFrame: frames.add,
        onStatus: statuses.add,
        onError: (e) => fail('不应报错：$e'),
      );
      addTearDown(client.stop);
      client.start();
      final deadline = DateTime.now().add(const Duration(seconds: 5));
      while (frames.length < 2 && DateTime.now().isBefore(deadline)) {
        await Future<void>.delayed(const Duration(milliseconds: 20));
      }
      expect(frames.map((f) => f['n']), [1, 2]);
      expect(statuses.first, SseStatus.connecting);
      expect(statuses, contains(SseStatus.online));
      client.stop();
      await Future<void>.delayed(const Duration(milliseconds: 100));
      expect(frames.length, 2);
    });

    test('404 握手终态报错不重连，错误消息取服务端 error 字段', () async {
      configureNativeHttp(baseUri: baseUri);
      final errors = <ApiException>[];
      final statuses = <SseStatus>[];
      final client = native_sse.SseClient(
        path: '/sse/gone',
        onFrame: (_) => fail('不应收到帧'),
        onStatus: statuses.add,
        onError: errors.add,
      );
      addTearDown(client.stop);
      client.start();
      final deadline = DateTime.now().add(const Duration(seconds: 5));
      while (errors.isEmpty && DateTime.now().isBefore(deadline)) {
        await Future<void>.delayed(const Duration(milliseconds: 20));
      }
      expect(errors, hasLength(1));
      expect(errors.single.status, 404);
      expect(errors.single.message, '对话不存在');
      expect(statuses.last, SseStatus.offline);
    });

    test('onFrame 抛错视为程序错误：停流上报 ApiException 不重连', () async {
      configureNativeHttp(baseUri: baseUri);
      final errors = <ApiException>[];
      final client = native_sse.SseClient(
        path: '/sse/ok',
        onFrame: (_) => throw StateError('bad frame shape'),
        onError: errors.add,
      );
      addTearDown(client.stop);
      client.start();
      final deadline = DateTime.now().add(const Duration(seconds: 5));
      while (errors.isEmpty && DateTime.now().isBefore(deadline)) {
        await Future<void>.delayed(const Duration(milliseconds: 20));
      }
      await Future<void>.delayed(const Duration(milliseconds: 150));
      expect(errors, hasLength(1));
      expect(errors.single.message, contains('事件帧处理失败'));
    });
  });
}
