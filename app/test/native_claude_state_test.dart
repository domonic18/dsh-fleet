import 'package:fleet/client/dto.dart';
import 'package:fleet/client/dto_native.dart';
import 'package:fleet/state/app_state.dart';
import 'package:fleet/state/native_claude_state.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

class _FakeApp extends AppStateController {
  int refreshCount = 0;

  @override
  Future<AgentsState> build() async => const AgentsState(workspaces: [], conversations: [], catalog: [], home: '/tmp');

  @override
  Future<void> refresh() async {
    refreshCount++;
  }
}

void main() {
  const session = NativeClaudeSession(
    sessionId: 's-1',
    title: '历史',
    preview: '',
    updatedAt: '2027-01-01T00:00:00.000Z',
  );

  ConversationRecord conversation() => ConversationRecord.fromJson({
    'id': 'c-1',
    'workspaceId': 'ws-1',
    'agentId': 'claude-code',
    'kind': 'claude-code',
    'title': 't',
    'createdAt': '2027-01-01T00:00:00.000Z',
    'updatedAt': '2027-01-01T00:00:00.000Z',
    'status': 'idle',
  });

  test('controller 自动拉取列表；导入时维护 busyId、重拉列表并刷新目录', () async {
    var items = <NativeClaudeSession>[session];
    var fetchCalls = 0;
    final app = _FakeApp();
    final container = ProviderContainer(overrides: [appStateProvider.overrideWith(() => app)]);
    addTearDown(container.dispose);

    late final NativeClaudeQuery query;
    query = (
      workspaceId: 'ws-1',
      fetcher: (id) async {
        fetchCalls++;
        return items;
      },
      importer: ({required workspaceId, required sessionId}) async {
        expect(container.read(nativeClaudeListProvider(query)).busyId, 's-1');
        items = const [];
        return conversation();
      },
    );
    final sub = container.listen(nativeClaudeListProvider(query), (_, _) {});
    addTearDown(sub.close);

    for (var i = 0; i < 10 && container.read(nativeClaudeListProvider(query)).items.isEmpty; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 5));
    }
    expect(container.read(nativeClaudeListProvider(query)).items, [session]);

    final imported = await container.read(nativeClaudeListProvider(query).notifier).importSession(session);
    expect(imported.id, 'c-1');
    final after = container.read(nativeClaudeListProvider(query));
    expect(after.busyId, isNull);
    expect(after.items, isEmpty);
    expect(fetchCalls, 2);
    expect(app.refreshCount, 1);
  });

  test('拉取失败保留已加载项并结束 loading；导入抛错也清 busyId', () async {
    var failFetch = false;
    final query = (
      workspaceId: 'ws-1',
      fetcher: (id) async {
        if (failFetch) throw StateError('scan failed');
        return [session];
      },
      importer: ({required workspaceId, required sessionId}) async => throw StateError('import failed'),
    );
    final container = ProviderContainer(overrides: [appStateProvider.overrideWith(_FakeApp.new)]);
    addTearDown(container.dispose);
    final sub = container.listen(nativeClaudeListProvider(query), (_, _) {});
    addTearDown(sub.close);

    for (var i = 0; i < 10 && container.read(nativeClaudeListProvider(query)).items.isEmpty; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 5));
    }
    failFetch = true;
    await container.read(nativeClaudeListProvider(query).notifier).load();
    final s = container.read(nativeClaudeListProvider(query));
    expect(s.loading, isFalse);
    expect(s.items, [session]);

    await expectLater(
      container.read(nativeClaudeListProvider(query).notifier).importSession(session),
      throwsStateError,
    );
    expect(container.read(nativeClaudeListProvider(query)).busyId, isNull);
  });
}
