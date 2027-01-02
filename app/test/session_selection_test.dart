import 'package:fleet/client/dto.dart';
import 'package:fleet/client/prefs.dart';
import 'package:fleet/client/sse.dart';
import 'package:fleet/state/app_state.dart';
import 'package:fleet/state/conversation.dart';
import 'package:fleet/state/dsh_state.dart';
import 'package:fleet/state/session_selection.dart';
import 'package:fleet/state/timeline.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

const _alpha = WorkspaceRecord(id: 'w1', path: '/Users/me/alpha', name: 'alpha', addedAt: '2026-12-01T00:00:00.000Z');
const _beta = WorkspaceRecord(id: 'w2', path: '/Users/me/beta', name: 'beta', addedAt: '2026-12-02T00:00:00.000Z');

const _old = ConversationRecord(
  id: 'c-old',
  workspaceId: 'w1',
  agentId: 'claude-code',
  kind: 'claude-code',
  title: '旧对话',
  createdAt: '2026-12-28T00:00:00.000Z',
  updatedAt: '2026-12-28T01:00:00.000Z',
  status: ConversationStatus.idle,
);
const _latest = ConversationRecord(
  id: 'c-latest',
  workspaceId: 'w1',
  agentId: 'claude-code',
  kind: 'claude-code',
  title: '最近对话',
  createdAt: '2026-12-28T00:00:00.000Z',
  updatedAt: '2026-12-28T03:00:00.000Z',
  status: ConversationStatus.idle,
);
// 空草稿：比最近对话更新，但缺省选中要跳过它
const _draft = ConversationRecord(
  id: 'c-draft',
  workspaceId: 'w1',
  agentId: 'claude-code',
  kind: 'claude-code',
  title: '',
  createdAt: '2026-12-28T00:00:00.000Z',
  updatedAt: '2026-12-28T05:00:00.000Z',
  status: ConversationStatus.idle,
);
const _betaTalk = ConversationRecord(
  id: 'c-beta',
  workspaceId: 'w2',
  agentId: 'claude-code',
  kind: 'claude-code',
  title: 'beta 对话',
  createdAt: '2026-12-28T00:00:00.000Z',
  updatedAt: '2026-12-28T02:00:00.000Z',
  status: ConversationStatus.idle,
);

const _agent = CatalogItem(
  id: 'claude-code',
  kind: 'claude-code',
  label: 'Claude Code',
  available: true,
  permissionModes: [],
  efforts: [],
);

const _state = AgentsState(
  workspaces: [_alpha, _beta],
  conversations: [_old, _latest, _draft, _betaTalk],
  catalog: [_agent],
  home: '/Users/me',
);
// 尾斜杠与工作区路径归一后相等
const _betaSession = SessionSummary(sessionId: 's-beta', cwd: '/Users/me/beta/', title: 'Beta 会话');
const _nowhereSession = SessionSummary(sessionId: 's-nowhere', cwd: '/tmp');

// 覆盖 build() 不起 SSE；按用例改写 live 态（改完要 invalidate，provider 缓存旧值）
ConversationState? liveDraft = ConversationState(
  conversation: _draft,
  timeline: Timeline(),
  sseStatus: SseStatus.online,
);

class _FakeConversation extends ConversationController {
  _FakeConversation(super.conversationId);

  @override
  ConversationState? build() => conversationId == _draft.id ? liveDraft : null;
}

class _FakeApp extends AppStateController {
  List<ConversationRecord> conversations = _state.conversations;
  final deleted = <String>[];

  AgentsState get data => AgentsState(
    workspaces: _state.workspaces,
    conversations: conversations,
    catalog: _state.catalog,
    home: _state.home,
  );

  @override
  Future<AgentsState> build() async => data;

  void restoreSnapshots() {
    conversations = _state.conversations;
    state = AsyncData(data);
  }

  @override
  Future<void> deleteConversation(String conversationId) async {
    deleted.add(conversationId);
    conversations = [
      for (final item in conversations)
        if (item.id != conversationId) item,
    ];
    state = AsyncData(data);
  }
}

class _FakeDsh extends DshStateController {
  _FakeDsh(this.sessions);

  final List<SessionSummary> sessions;

  @override
  Future<DshState> build() async => DshState(engine: 'ready', sessions: sessions, source: 'engine');
}

const _none = NoSelection();

void main() {
  group('resolveSelection', () {
    test('无数据 / 无机器人全空', () {
      expect(resolveSelection(null, const [], _none), _none);
      expect(
        resolveSelection(const AgentsState(workspaces: [], conversations: [], catalog: [], home: '/'), const [], _none),
        _none,
      );
    });

    test('无显式选中：首个机器人 + 最近对话，跳过更新的空草稿', () {
      expect(resolveSelection(_state, const [], _none), const ConversationSelection('w1', 'c-latest'));
    });

    test('显式选中的空草稿保留；失效或他 bot 的会话回退', () {
      expect(
        resolveSelection(_state, const [], const ConversationSelection('w1', 'c-draft')),
        const ConversationSelection('w1', 'c-draft'),
      );
      expect(
        resolveSelection(_state, const [], const ConversationSelection('w1', 'gone')),
        const ConversationSelection('w1', 'c-latest'),
      );
      expect(
        resolveSelection(_state, const [], const ConversationSelection('w1', 'c-beta')),
        const ConversationSelection('w1', 'c-latest'),
      );
    });

    test('机器人失效回退首个；DSH 会话按归一化 cwd 归属，没有对话时回落首个会话', () {
      expect(
        resolveSelection(_state, const [_nowhereSession], const BotSelection('gone')),
        const ConversationSelection('w1', 'c-latest'),
      );
      expect(
        resolveSelection(_state, const [_nowhereSession, _betaSession], const BotSelection('w2')),
        const ConversationSelection('w2', 'c-beta'),
      );
      const noTalk = AgentsState(workspaces: [_beta], conversations: [], catalog: [], home: '/Users/me');
      expect(
        resolveSelection(noTalk, const [_nowhereSession, _betaSession], _none),
        const DshSessionSelection('w2', 's-beta'),
      );
      expect(
        resolveSelection(noTalk, const [_betaSession], const DshSessionSelection('w2', 's-beta')),
        const DshSessionSelection('w2', 's-beta'),
      );
      expect(
        resolveSelection(noTalk, const [_betaSession], const DshSessionSelection('w2', 's-gone')),
        const DshSessionSelection('w2', 's-beta'),
      );
    });

    // macOS 的 /tmp → /private/tmp：机器人按符号链接路径登记，引擎回报的会话目录却是真实路径
    test('机器人路径经符号链接登记：DSH 会话按真实路径归属，建完即选中', () {
      const linked = WorkspaceRecord(
        id: 'w3',
        path: '/tmp/scratch',
        name: 'scratch',
        addedAt: '2026-12-03T00:00:00.000Z',
        realPath: '/private/tmp/scratch',
      );
      const state = AgentsState(workspaces: [linked], conversations: [], catalog: [], home: '/Users/me');
      const session = SessionSummary(sessionId: 's-linked', cwd: '/private/tmp/scratch');
      expect(
        resolveSelection(state, const [session], const DshSessionSelection('w3', 's-linked')),
        const DshSessionSelection('w3', 's-linked'),
      );
      expect(resolveSelection(state, const [session], _none), const DshSessionSelection('w3', 's-linked'));
      // 没有真实路径（目录已不可达）时只认原路径
      const gone = WorkspaceRecord(
        id: 'w3',
        path: '/tmp/scratch',
        name: 'scratch',
        addedAt: '2026-12-03T00:00:00.000Z',
      );
      const goneState = AgentsState(workspaces: [gone], conversations: [], catalog: [], home: '/Users/me');
      expect(resolveSelection(goneState, const [session], _none), const BotSelection('w3'));
    });
  });

  group('SessionSelectionController', () {
    late _FakeApp app;
    late ProviderContainer container;
    SessionSelectionController controller() => container.read(sessionSelectionProvider.notifier);
    Future<void> settle() => Future<void>.delayed(Duration.zero);

    setUp(() async {
      // 选中项落偏好（进程内内存表），每个用例从「没存过」开始
      writePref('fleet.selection', '');
      liveDraft = ConversationState(conversation: _draft, timeline: Timeline(), sseStatus: SseStatus.online);
      app = _FakeApp();
      container = ProviderContainer(
        overrides: [
          appStateProvider.overrideWith(() => app),
          dshStateProvider.overrideWith(() => _FakeDsh(const [_betaSession, _nowhereSession])),
          conversationProvider.overrideWith2(_FakeConversation.new),
        ],
      );
      addTearDown(container.dispose);
      await container.read(appStateProvider.future);
      await container.read(dshStateProvider.future);
    });

    test('选中项编码 / 解码往返；认不出的内容按没存过', () {
      for (final selection in [
        const NoSelection(),
        const BotSelection('w1'),
        const ConversationSelection('w1', 'c1'),
        const DshSessionSelection('w1', 's1'),
      ]) {
        expect(decodeSelection(encodeSelection(selection)), selection);
      }
      expect(decodeSelection(null), const NoSelection());
      expect(decodeSelection(''), const NoSelection());
      expect(decodeSelection('not json'), const NoSelection());
      expect(decodeSelection('["conversation","w1"]'), const NoSelection());
    });

    test('切换选中写入偏好；新容器读回上次选中（刷新后经 resolveSelection 校验回位）', () async {
      controller().selectConversation(_betaTalk.id);
      expect(readPref('fleet.selection'), encodeSelection(const ConversationSelection('w2', 'c-beta')));
      final next = ProviderContainer(
        overrides: [
          appStateProvider.overrideWith(() => app),
          dshStateProvider.overrideWith(() => _FakeDsh(const [_betaSession, _nowhereSession])),
          conversationProvider.overrideWith2(_FakeConversation.new),
        ],
      );
      addTearDown(next.dispose);
      final restored = next.read(sessionSelectionProvider);
      expect(restored, const ConversationSelection('w2', 'c-beta'));
      expect(resolveSelection(app.data, const [_betaSession, _nowhereSession], restored), restored);
    });

    test('不传机器人时按会话 / DSH 会话自己的归属选（组可以只展开不选中）', () async {
      controller().selectConversation(_betaTalk.id);
      expect(container.read(sessionSelectionProvider), const ConversationSelection('w2', 'c-beta'));
      expect(container.read(effectiveSelectionProvider), const ConversationSelection('w2', 'c-beta'));

      controller().selectSession(_betaSession.sessionId);
      expect(container.read(sessionSelectionProvider), const DshSessionSelection('w2', 's-beta'));
      expect(container.read(effectiveSelectionProvider), const DshSessionSelection('w2', 's-beta'));

      // 查不到归属的回落当前机器人
      controller().selectSession('s-x');
      expect(container.read(sessionSelectionProvider).workspaceId, 'w2');
    });

    test('切换选中丢掉空草稿；相等不触发', () async {
      controller().selectConversation(_draft.id);
      expect(container.read(effectiveSelectionProvider), const ConversationSelection('w1', 'c-draft'));

      controller().selectConversation(_draft.id);
      controller().selectWorkspace(_alpha.id);
      await settle();
      expect(app.deleted, [_draft.id]);
      expect(container.read(sessionSelectionProvider), const BotSelection('w1'));
    });

    test('live 在跑或已有条目时不丢草稿', () async {
      liveDraft = ConversationState(
        conversation: const ConversationRecord(
          id: 'c-draft',
          workspaceId: 'w1',
          agentId: 'claude-code',
          kind: 'claude-code',
          title: '',
          createdAt: '',
          updatedAt: '',
          status: ConversationStatus.running,
        ),
        timeline: Timeline(),
        sseStatus: SseStatus.online,
      );
      controller().selectConversation(_draft.id);
      controller().selectConversation(_latest.id);
      await settle();
      expect(app.deleted, isEmpty);

      final sent = Timeline();
      sent.entries.add(const UserEntry('已发送'));
      liveDraft = ConversationState(conversation: _draft, timeline: sent, sseStatus: SseStatus.online);
      container.invalidate(conversationProvider(_draft.id));
      controller().selectConversation(_draft.id);
      controller().selectSession('s-x', workspaceId: _beta.id);
      await settle();
      expect(app.deleted, isEmpty);
      expect(container.read(sessionSelectionProvider), const DshSessionSelection('w2', 's-x'));
    });

    test('删除时打开的对话撤销后重开；期间切走即作废；非选中对话删除不影响', () async {
      controller().selectConversation(_latest.id);
      controller().forgetDeleted(_old.id);
      expect(container.read(sessionSelectionProvider), const ConversationSelection('w1', 'c-latest'));

      await app.deleteConversation(_latest.id);
      controller().forgetDeleted(_latest.id);
      expect(container.read(sessionSelectionProvider), const BotSelection('w1'));
      // 快照里被删对话已不在，回落到旧对话
      expect(container.read(effectiveSelectionProvider), const ConversationSelection('w1', 'c-old'));
      app.restoreSnapshots();
      controller().restoreDeleted(_latest.id);
      expect(container.read(sessionSelectionProvider), const ConversationSelection('w1', 'c-latest'));

      controller().forgetDeleted(_latest.id);
      controller().selectConversation(_old.id);
      controller().restoreDeleted(_latest.id);
      expect(container.read(sessionSelectionProvider), const ConversationSelection('w1', 'c-old'));
    });
  });
}
