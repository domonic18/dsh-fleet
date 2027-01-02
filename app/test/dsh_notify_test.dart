import 'package:fleet/state/app_notifications.dart';
import 'package:fleet/state/dsh_session.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'sse_fixture.dart';

Map<String, dynamic> _event(String type, {Map<String, dynamic> data = const {}}) => {
  'type': type,
  'seq': 0,
  'time': 0,
  'data': data,
};

Map<String, dynamic> _userMessage(String text) => _event(
  'user/message',
  data: {
    'source': {'kind': 'user'},
    'content': [
      {'type': 'text', 'text': text},
    ],
  },
);

void main() {
  test('打开着的 DSH 会话回合收尾发系统通知：完成 / 出错；没在跑的回合不发', () {
    final shown = <(String, String)>[];
    final sse = FakeSseFactory();
    final container = ProviderContainer(
      overrides: [
        sse.override,
        appNotificationsProvider.overrideWithValue(
          NotificationsGateway(
            enabled: () => true,
            hidden: () => true,
            permission: () => 'granted',
            show: (title, body) => shown.add((title, body)),
          ),
        ),
      ],
    );
    addTearDown(container.dispose);
    const sessionId = 'session-abcdef1234567890';
    container.read(dshSessionProvider(sessionId).notifier);
    final stream = sse.connections.single;
    stream.emit({
      'kind': 'snapshot',
      'snapshot': {
        'header': {'cwd': '/repo'},
        'projections': {
          'values': {'title': 'DSH 标题'},
        },
        'records': <dynamic>[],
      },
    });
    // 没有回合在跑时收到收尾事件（重连补发）不发通知
    stream.emit({'kind': 'event', 'event': _event('turn/end')});
    expect(shown, isEmpty);

    stream.emit({'kind': 'event', 'event': _userMessage('你好')});
    stream.emit({'kind': 'event', 'event': _event('turn/start')});
    expect(container.read(dshSessionProvider(sessionId))?.projection?.running, isTrue);
    stream.emit({
      'kind': 'event',
      'event': _event(
        'turn/end',
        data: {
          'reason': {'kind': 'completed'},
        },
      ),
    });
    expect(shown, [('DSH 标题', '回合完成')]);

    stream.emit({'kind': 'event', 'event': _userMessage('再来')});
    stream.emit({'kind': 'event', 'event': _event('turn/start')});
    stream.emit({
      'kind': 'event',
      'event': _event(
        'turn/end',
        data: {
          'reason': {'kind': 'error', 'message': '挂了'},
        },
      ),
    });
    expect(shown, [('DSH 标题', '回合完成'), ('DSH 标题', '回合出错')]);
  });
}
