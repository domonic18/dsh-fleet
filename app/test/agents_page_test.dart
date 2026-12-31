import 'package:fleet/client/dto.dart';
import 'package:fleet/client/dto_file_tree.dart';
import 'package:fleet/client/prefs.dart';
import 'package:fleet/client/sse.dart';
import 'package:fleet/state/app_state.dart';
import 'package:fleet/state/conversation.dart';
import 'package:fleet/state/dsh_projection.dart';
import 'package:fleet/state/file_preview.dart';
import 'package:fleet/state/file_tree.dart';
import 'package:fleet/state/dsh_state.dart';
import 'package:fleet/state/session_selection.dart';
import 'package:fleet/state/shell_nav.dart';
import 'package:fleet/state/timeline.dart';
import 'package:fleet/ui/agents/agents_page.dart';
import 'package:fleet/ui/agents/new_chat_page.dart';
import 'package:fleet/ui/agents/agents_sidebar.dart';
import 'package:fleet/ui/agents/bot_row.dart';
import 'package:fleet/ui/agents/conversation_list_column.dart';
import 'package:fleet/ui/agents/conversation_view.dart';
import 'package:fleet/ui/agents/empty_chat.dart';
import 'package:fleet/ui/agents/file_preview_pane.dart';
import 'package:fleet/ui/agents/file_tree_tab.dart';
import 'package:fleet/ui/dsh/session_view.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

const _alpha = WorkspaceRecord(id: 'w1', path: '/Users/me/alpha', name: 'alpha', addedAt: '2026-12-01T00:00:00.000Z');
const _beta = WorkspaceRecord(id: 'w2', path: '/Users/me/beta', name: 'beta', addedAt: '2026-12-02T00:00:00.000Z');
const _gamma = WorkspaceRecord(id: 'w3', path: '/Users/me/gamma', name: 'gamma', addedAt: '2026-12-03T00:00:00.000Z');

const _c1 = ConversationRecord(
  id: 'c1',
  workspaceId: 'w1',
  agentId: 'claude-code',
  kind: 'claude-code',
  title: '旧对话',
  createdAt: '2026-12-28T00:00:00.000Z',
  updatedAt: '2026-12-28T01:00:00.000Z',
  status: ConversationStatus.idle,
);
const _c2 = ConversationRecord(
  id: 'c2',
  workspaceId: 'w1',
  agentId: 'claude-code',
  kind: 'claude-code',
  title: '最近对话',
  createdAt: '2026-12-28T00:00:00.000Z',
  updatedAt: '2026-12-28T03:00:00.000Z',
  status: ConversationStatus.idle,
);
const _c3 = ConversationRecord(
  id: 'c3',
  workspaceId: 'w2',
  agentId: 'claude-code',
  kind: 'claude-code',
  title: 'beta 对话',
  createdAt: '2026-12-28T00:00:00.000Z',
  updatedAt: '2026-12-28T02:00:00.000Z',
  status: ConversationStatus.idle,
);
// 空草稿：alpha 里最新，但默认选中要跳过它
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

const _agent = CatalogItem(
  id: 'claude-code',
  kind: 'claude-code',
  label: 'Claude Code',
  available: true,
  permissionModes: ['default', 'plan'],
  efforts: ['low', 'medium', 'high'],
  defaultModel: 'sonnet',
  defaultPermissionMode: 'plan',
);

const _dshSession = SessionSummary(sessionId: 's-gamma-123456', cwd: '/Users/me/gamma/', title: 'Gamma 会话');

class _FakeApp extends AppStateController {
  _FakeApp();
  var conversations = <ConversationRecord>[_c1, _c2, _c3, _draft];
  final deleted = <String>[];

  @override
  Future<AgentsState> build() async =>
      AgentsState(workspaces: const [_alpha, _beta, _gamma], conversations: conversations, catalog: const [_agent], home: '/Users/me');

  void setConversations(List<ConversationRecord> next) {
    conversations = next;
    state = AsyncData(AgentsState(workspaces: const [_alpha, _beta, _gamma], conversations: next, catalog: const [_agent], home: '/Users/me'));
  }

  @override
  Future<void> deleteConversation(String conversationId) async {
    deleted.add(conversationId);
    setConversations([for (final item in conversations) if (item.id != conversationId) item]);
  }
}

class _FakeDsh extends DshStateController {
  _FakeDsh(this._sessions);

  final List<SessionSummary> _sessions;

  @override
  Future<DshState> build() async => DshState(engine: 'ready', sessions: _sessions, source: 'engine');
}

final _records = {'c1': _c1, 'c2': _c2, 'c3': _c3, 'c-draft': _draft};

// 覆盖 build() 不起 SSE
class _FakeConversation extends ConversationController {
  _FakeConversation(super.conversationId);

  @override
  ConversationState? build() => ConversationState(conversation: _records[conversationId], timeline: Timeline(), sseStatus: SseStatus.online);
}

class _FakeDshSession extends DshSessionController {
  _FakeDshSession(super.sessionId);

  @override
  DshSessionState? build() => DshSessionState(
    projection: const DshProjection(entries: [], running: false, title: 'Gamma 会话', workingDirectory: '/Users/me/gamma'),
    sseStatus: SseStatus.online,
  );
}

// conversationCollapsed：null = 模拟首次打开（不设偏好，走默认值 = 收起）；默认展开便于点会话列里的行
Future<_FakeApp> _pumpPage(WidgetTester tester, {List<SessionSummary> sessions = const [], _FakeApp? app, bool? conversationCollapsed = false}) async {
  writePref('fleet.conversationColumnCollapsed', conversationCollapsed == null ? '' : (conversationCollapsed ? '1' : '0'));
  // 选中项落偏好（进程内内存表），每个用例从「没存过」开始
  writePref('fleet.selection', '');
  tester.view.physicalSize = const Size(1400, 900);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  final notifier = app ?? _FakeApp();
  await tester.pumpWidget(
    ProviderScope(
      // 同一测试里二次 pumpWidget 换偏好：不带 key 会复用旧容器
      key: UniqueKey(),
      overrides: [
        appStateProvider.overrideWith(() => notifier),
        dshStateProvider.overrideWith(() => _FakeDsh(sessions)),
        conversationProvider.overrideWith2(_FakeConversation.new),
        dshSessionProvider.overrideWith2(_FakeDshSession.new),
        dshModelsProvider.overrideWith((ref) async => const ModelsCatalog(defaultRef: null, routableProviders: [], groups: [])),
        dshPermissionsProvider.overrideWith((ref) async => const DshPermissionCatalog(options: [], defaultPreset: '')),
        fileTreeProvider.overrideWith((ref, path) async => FileTreeListing(path: path, entries: const [], truncated: false)),
        gitStatusProvider.overrideWith((ref, path) async => const GitUnavailable(reason: 'not-repository')),
        fileFindProvider.overrideWith((ref, args) async => const FileFindListing(paths: [], truncated: false)),
        fileContentProvider.overrideWith((ref, path) async => TextFileContent(path: path, name: 'README.md', size: 3, mtime: 0, text: '# a', truncated: false)),
      ],
      child: const MaterialApp(home: Scaffold(body: AgentsPage())),
    ),
  );
  await tester.pumpAndSettle();
  return notifier;
}

Finder inSidebar(String text) => find.descendant(of: find.byType(AgentsSidebar), matching: find.text(text));


void main() {
  testWidgets('打开文件预览不重挂详情面板：文件树过滤框与展开态保留', (tester) async {
    writePref('fleet.detailPanelTab', 'files');
    // 预览列打开时三列并排需要页面区 ≥1102：会话列收起才留得下详情面板
    await _pumpPage(tester, conversationCollapsed: true);
    expect(find.byType(FileTreeTab), findsOneWidget);
    final before = tester.state(find.byType(FileTreeTab));
    final field = find.descendant(of: find.byType(FileTreeTab), matching: find.byType(TextField));
    await tester.enterText(field, 'guide');
    await tester.pump(const Duration(milliseconds: 250));
    final container = ProviderScope.containerOf(tester.element(find.byType(FileTreeTab)));
    container.read(filePreviewProvider.notifier).open(workspacePath: '/Users/me/alpha', path: '/Users/me/alpha/README.md');
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.byType(FilePreviewPane), findsOneWidget);
    expect(tester.state(find.byType(FileTreeTab)), same(before));
    expect(tester.widget<TextField>(field).controller?.text, 'guide');
  });

  testWidgets('默认选中最近对话（跳过空草稿）；点组头选机器人，点行选对话', (tester) async {
    await _pumpPage(tester);
    expect(tester.widget<ConversationView>(find.byType(ConversationView)).conversationId, 'c2');
    // 草稿不在列表里，只有选中时才常显
    expect(inSidebar('旧对话'), findsOneWidget);
    expect(find.text('新对话'), findsNothing);
    expect(find.text('本机 · alpha'), findsOneWidget);

    // beta 组按最近消息倒序排在前面；点组头展开并选中该机器人
    await tester.tap(inSidebar('beta'));
    await tester.pumpAndSettle();
    expect(tester.widget<ConversationView>(find.byType(ConversationView)).conversationId, 'c3');
    // alpha 跟随选中收起了：点组头重新展开
    expect(inSidebar('旧对话'), findsNothing);
    await tester.tap(inSidebar('alpha'));
    await tester.pumpAndSettle();
    expect(tester.widget<ConversationView>(find.byType(ConversationView)).conversationId, 'c2');

    await tester.tap(inSidebar('旧对话'));
    await tester.pumpAndSettle();
    expect(tester.widget<ConversationView>(find.byType(ConversationView)).conversationId, 'c1');
  });

  testWidgets('机器人没有外部对话时默认显示同目录的 DSH 会话', (tester) async {
    await _pumpPage(tester, sessions: const [_dshSession]);
    expect(find.byType(DshSessionView), findsNothing);
    expect(find.byType(ConversationView), findsOneWidget);

    await tester.tap(inSidebar('gamma'));
    await tester.pumpAndSettle();
    expect(find.byType(ConversationView), findsNothing);
    expect(tester.widget<DshSessionView>(find.byType(DshSessionView)).sessionId, 's-gamma-123456');
    expect(find.text('本机 · gamma'), findsOneWidget);
  });

  testWidgets('显式选中空草稿时常显在组内最前；切走后草稿被丢弃', (tester) async {
    final app = await _pumpPage(tester);
    final container = ProviderScope.containerOf(tester.element(find.byType(AgentsPage)));
    container.read(sessionSelectionProvider.notifier).selectConversation('c-draft');
    await tester.pumpAndSettle();
    expect(tester.widget<ConversationView>(find.byType(ConversationView)).conversationId, 'c-draft');
    expect(inSidebar('新对话'), findsOneWidget);

    await tester.tap(inSidebar('beta'));
    await tester.pumpAndSettle();
    expect(app.deleted, ['c-draft']);
    expect(inSidebar('新对话'), findsNothing);
  });

  testWidgets('删除正打开的对话经选中态 notifier 撤销重开；期间切走即作废', (tester) async {
    final app = await _pumpPage(tester);
    final container = ProviderScope.containerOf(tester.element(find.byType(AgentsPage)));
    final selection = container.read(sessionSelectionProvider.notifier);
    selection.selectConversation('c1');
    await tester.pumpAndSettle();
    expect(tester.widget<ConversationView>(find.byType(ConversationView)).conversationId, 'c1');

    await app.deleteConversation('c1');
    selection.forgetDeleted('c1');
    await tester.pumpAndSettle();
    // 回落到 alpha 其余对话里最近的
    expect(tester.widget<ConversationView>(find.byType(ConversationView)).conversationId, 'c2');

    app.setConversations(const [_c1, _c2, _c3, _draft]);
    selection.restoreDeleted('c1');
    await tester.pumpAndSettle();
    expect(tester.widget<ConversationView>(find.byType(ConversationView)).conversationId, 'c1');

    // 删除后切走：撤销不再重开
    await app.deleteConversation('c1');
    selection.forgetDeleted('c1');
    selection.selectConversation('c2');
    app.setConversations(const [_c1, _c2, _c3, _draft]);
    selection.restoreDeleted('c1');
    await tester.pumpAndSettle();
    expect(tester.widget<ConversationView>(find.byType(ConversationView)).conversationId, 'c2');
  });

  testWidgets('新建对话请求：按标题栏 [+] 触发，打开全页新建对话，默认机器人 = 当前选中', (tester) async {
    await _pumpPage(tester);
    final container = ProviderScope.containerOf(tester.element(find.byType(AgentsPage)));
    container.read(sessionSelectionProvider.notifier).selectWorkspace('w3');
    await tester.pumpAndSettle();
    expect(find.byType(EmptyChat), findsOneWidget);

    container.read(newChatRequestProvider.notifier).request();
    await tester.pumpAndSettle();
    expect(find.byType(NewChatPage), findsOneWidget);
    expect(find.text('今天要做什么？'), findsOneWidget);
    expect(find.text('gamma'), findsOneWidget);
    await tester.tap(find.byTooltip('返回'));
    await tester.pumpAndSettle();
    expect(find.byType(NewChatPage), findsNothing);
  });

  testWidgets('侧栏收起偏好持久化：收起后侧栏不渲染，机器人名仍在标题胶囊', (tester) async {
    writePref('fleet.sidebarCollapsed', '1');
    await _pumpPage(tester);
    expect(find.byType(AgentsSidebar), findsNothing);
    expect(find.byType(ConversationView), findsOneWidget);
    expect(find.text('本机 · alpha'), findsOneWidget);

    // 偏好在 provider build 时读一次：换值要换容器
    writePref('fleet.sidebarCollapsed', '0');
    await _pumpPage(tester);
    expect(find.byType(AgentsSidebar), findsOneWidget);
    expect(find.byType(BotRow), findsNWidgets(3));
  });

  testWidgets('会话列默认收起：只有机器人列，点机器人直接切主区会话；展开钮露出会话列并落盘，再点收起', (tester) async {
    await _pumpPage(tester, conversationCollapsed: null);
    expect(find.byType(ConversationListColumn), findsNothing);
    expect(inSidebar('alpha'), findsOneWidget);
    expect(tester.widget<ConversationView>(find.byType(ConversationView)).conversationId, 'c2');

    // 点机器人：主区直接切到它的最近会话
    await tester.tap(inSidebar('beta'));
    await tester.pumpAndSettle();
    expect(tester.widget<ConversationView>(find.byType(ConversationView)).conversationId, 'c3');

    // 点「展开会话列表」：会话列出现（beta 的对话），偏好落盘
    await tester.tap(find.byTooltip('展开会话列表'));
    await tester.pumpAndSettle();
    expect(readPref('fleet.conversationColumnCollapsed'), '0');
    expect(find.byType(ConversationListColumn), findsOneWidget);
    expect(find.descendant(of: find.byType(ConversationListColumn), matching: find.text('beta 对话')), findsOneWidget);

    // 再点「收起会话列表」：会话列消失，偏好落盘
    await tester.tap(find.byTooltip('收起会话列表'));
    await tester.pumpAndSettle();
    expect(readPref('fleet.conversationColumnCollapsed'), '1');
    expect(find.byType(ConversationListColumn), findsNothing);
    expect(tester.widget<ConversationView>(find.byType(ConversationView)).conversationId, 'c3');
  });

  testWidgets('会话列展开偏好跨刷新保持：偏好为展开时重开就有会话列，收起偏好同样保持', (tester) async {
    await _pumpPage(tester);
    expect(find.byType(ConversationListColumn), findsOneWidget);
    await _pumpPage(tester, conversationCollapsed: true);
    expect(find.byType(ConversationListColumn), findsNothing);
    await _pumpPage(tester, conversationCollapsed: true);
    expect(readPref('fleet.conversationColumnCollapsed'), '1');
    expect(find.byType(ConversationListColumn), findsNothing);
  });

}
