import 'dart:convert';
import 'dart:io';

import 'package:fleet/client/agents_api.dart';
import 'package:fleet/client/native_http_config.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  late HttpServer server;
  String? importedBody;
  const sid = '11111111-1111-4111-8111-111111111111';

  setUp(() async {
    importedBody = null;
    server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    server.listen((request) async {
      final body = await utf8.decoder.bind(request).join();
      request.response.headers.contentType = ContentType.json;
      if (request.uri.path == '/api/agents/native-sessions/list') {
        request.response.write(
          jsonEncode({
            'ok': true,
            'sessions': [
              {
                'sessionId': sid,
                'title': '标题',
                'preview': '预览',
                'updatedAt': '2026-12-20T00:00:00.000Z',
              },
            ],
          }),
        );
      } else if (request.uri.path == '/api/agents/native-sessions/import') {
        importedBody = body;
        request.response.write(
          jsonEncode({
            'ok': true,
            'conversation': {
              'id': 'c1',
              'workspaceId': 'w1',
              'agentId': 'claude-code',
              'kind': 'claude-code',
              'title': '标题',
              'createdAt': '2026-12-20T00:00:00.000Z',
              'updatedAt': '2026-12-20T00:00:00.000Z',
              'status': 'idle',
            },
          }),
        );
      } else {
        request.response.statusCode = 404;
        request.response.write('{}');
      }
      await request.response.close();
    });
    configureNativeHttp(baseUri: Uri.parse('http://127.0.0.1:${server.port}/'));
  });

  tearDown(() async {
    resetNativeHttp();
    await server.close(force: true);
  });

  test('原生历史 list / import 请求路径与 DTO 解析', () async {
    final list = await fetchNativeClaudeSessions('w1');
    expect(list.single.sessionId, sid);
    expect(list.single.title, '标题');
    final conv = await importNativeClaudeSession(
      workspaceId: 'w1',
      sessionId: sid,
    );
    expect(conv.id, 'c1');
    expect(jsonDecode(importedBody!), {'workspaceId': 'w1', 'sessionId': sid});
  });
}
