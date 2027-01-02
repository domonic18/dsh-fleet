import 'dart:async';

import 'package:fleet/client/dto.dart';
import 'package:fleet/state/app_state.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

Map<String, dynamic> _snapshot({String status = 'idle', String title = '标题'}) => {
  'workspaces': <Object>[],
  'catalog': <Object>[],
  'home': '/h',
  'conversations': [
    {
      'id': 'c1',
      'workspaceId': 'w1',
      'agentId': 'claude-code',
      'kind': 'claude-code',
      'title': title,
      'createdAt': '2026-12-31T00:00:00.000Z',
      'updatedAt': '2026-12-31T00:10:00.000Z',
      'status': status,
    },
  ],
};

// 内存数据源：按序返回快照，用完后重复最后一份；failure 非空时抛错
class _FakeApp extends AppStateController {
  _FakeApp(this.snapshots);

  List<Map<String, dynamic>> snapshots;
  int fetches = 0;
  Object? failure;

  @override
  Future<Map<String, dynamic>> fetchState() async {
    final index = fetches < snapshots.length ? fetches : snapshots.length - 1;
    fetches += 1;
    if (failure != null) throw failure!;
    return snapshots[index];
  }
}

// 请求挂在 Completer 上：测试决定先后返回顺序
class _GatedApp extends AppStateController {
  final pending = <Completer<Map<String, dynamic>>>[];

  @override
  Future<Map<String, dynamic>> fetchState() {
    final completer = Completer<Map<String, dynamic>>();
    pending.add(completer);
    return completer.future;
  }
}

Future<({ProviderContainer container, _FakeApp app, List<AgentsState> seen})> _pump(
  WidgetTester tester,
  List<Map<String, dynamic>> snapshots,
) async {
  final app = _FakeApp(snapshots);
  final container = ProviderContainer(overrides: [appStateProvider.overrideWith(() => app)]);
  final seen = <AgentsState>[];
  container.listen(appStateProvider, (_, next) {
    if (next.hasValue) seen.add(next.requireValue);
  });
  await tester.pump();
  return (container: container, app: app, seen: seen);
}

void main() {
  testWidgets('同一份快照 sync 不换实例、不通知订阅方；内容变了才换', (tester) async {
    final rig = await _pump(tester, [_snapshot(), _snapshot(), _snapshot(title: '改名'), _snapshot(title: '改名')]);
    final first = rig.container.read(appStateProvider).requireValue;
    final rebuilds = rig.seen.length;
    await rig.app.sync();
    expect(identical(rig.container.read(appStateProvider).requireValue, first), isTrue);
    expect(rig.seen.length, rebuilds);
    await rig.app.sync();
    expect(identical(rig.container.read(appStateProvider).requireValue, first), isFalse);
    expect(rig.seen.length, rebuilds + 1);
    expect(rig.container.read(appStateProvider).requireValue.conversations.single.title, '改名');
    await rig.app.refresh();
    expect(rig.seen.length, rebuilds + 1);
    rig.container.dispose();
  });

  testWidgets('快照里有对话在跑就每 3 秒重拉目录，全空闲即停', (tester) async {
    final rig = await _pump(tester, [_snapshot(status: 'running'), _snapshot(status: 'running'), _snapshot()]);
    expect(rig.app.fetches, 1);
    await tester.pump(const Duration(seconds: 3));
    expect(rig.app.fetches, 2);
    await tester.pump(const Duration(seconds: 3));
    expect(rig.app.fetches, 3);
    expect(rig.container.read(appStateProvider).requireValue.conversations.single.status, ConversationStatus.idle);
    await tester.pump(const Duration(seconds: 30));
    expect(rig.app.fetches, 3);
    rig.container.dispose();
  });

  testWidgets('refresh 失败把页面打成错误态，恢复后换回（快照内容没变也换回）；sync 失败保留旧快照', (tester) async {
    final rig = await _pump(tester, [_snapshot()]);
    rig.app
      ..failure = Exception('网络断了')
      ..snapshots = [_snapshot()];
    await rig.app.sync();
    expect(rig.container.read(appStateProvider).hasError, isFalse);
    await rig.app.refresh();
    expect(rig.container.read(appStateProvider).hasError, isTrue);
    rig.app.failure = null;
    await rig.app.refresh();
    final recovered = rig.container.read(appStateProvider);
    expect(recovered.hasError, isFalse);
    expect(recovered.requireValue.conversations.single.title, '标题');
    rig.container.dispose();
  });

  testWidgets('更早发出的请求迟到，不盖掉后来的新快照', (tester) async {
    final app = _GatedApp();
    final container = ProviderContainer(overrides: [appStateProvider.overrideWith(() => app)]);
    container.listen(appStateProvider, (_, _) {});
    app.pending.single.complete(_snapshot(title: '初版'));
    await tester.pump();
    unawaited(app.sync());
    unawaited(app.refresh());
    app.pending[2].complete(_snapshot(title: '改名'));
    await tester.pump();
    app.pending[1].complete(_snapshot(title: '初版'));
    await tester.pump();
    expect(container.read(appStateProvider).requireValue.conversations.single.title, '改名');
    container.dispose();
  });

  testWidgets('没有对话在跑时不轮询', (tester) async {
    final rig = await _pump(tester, [_snapshot()]);
    await tester.pump(const Duration(seconds: 30));
    expect(rig.app.fetches, 1);
    rig.container.dispose();
  });
}
