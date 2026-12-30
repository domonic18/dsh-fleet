import 'package:fleet/client/dto.dart';
import 'package:fleet/client/prefs.dart';
import 'package:fleet/client/sse.dart';
import 'package:fleet/state/app_state.dart';
import 'package:fleet/state/conversation.dart';
import 'package:fleet/state/dsh_projection.dart';
import 'package:fleet/state/dsh_state.dart';
import 'package:fleet/state/timeline.dart';
import 'package:fleet/ui/agents/agents_page.dart';
import 'package:fleet/ui/agents/conversation_panel.dart';
import 'package:fleet/ui/agents/conversation_view.dart';
import 'package:fleet/ui/agents/empty_chat.dart';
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
  status: 'idle',
);
const _c2 = ConversationRecord(
  id: 'c2',
  workspaceId: 'w1',
  agentId: 'claude-code',
  kind: 'claude-code',
  title: '最近对话',
  createdAt: '2026-12-28T00:00:00.000Z',
  updatedAt: '2026-12-28T03:00:00.000Z',
  status: 'idle',
);
const _c3 = ConversationRecord(
  id: 'c3',
  workspaceId: 'w2',
  agentId: 'claude-code',
  kind: 'claude-code',
  title: 'beta 对话',
  createdAt: '2026-12-28T00:00:00.000Z',
  updatedAt: '2026-12-28T02:00:00.000Z',
  status: 'idle',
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

class _FakeApp extends AppStateNotifier {
  @override
  Future<AgentsState> build() async => const AgentsState(
    workspaces: [_alpha, _beta, _gamma],
    conversations: [_c1, _c2, _c3],
    catalog: [_agent],
    home: '/Users/me',
  );
}

class _FakeDsh extends DshSessionsNotifier {
  _FakeDsh(this._sessions);

  final List<SessionSummary> _sessions;

  @override
  Future<DshState> build() async => DshState(engine: 'ready', sessions: _sessions, source: 'engine');
}

const _records = {'c1': _c1, 'c2': _c2, 'c3': _c3};

// 覆盖 build() 不起 SSE
class _FakeConversation extends ConversationController {
  _FakeConversation(super.conversationId);

  @override
  ConversationState? build() =>
      ConversationState(conversation: _records[conversationId], timeline: Timeline(), sseStatus: SseStatus.online);
}

class _FakeDshSession extends DshSessionController {
  _FakeDshSession(super.sessionId);

  @override
  DshSessionState? build() => DshSessionState(
    projection: const DshProjection(entries: [], running: false, title: 'Gamma 会话', workingDirectory: '/Users/me/gamma'),
    sseStatus: SseStatus.online,
  );
}

Future<void> _pumpPage(WidgetTester tester, {List<SessionSummary> sessions = const []}) async {
  tester.view.physicalSize = const Size(1400, 900);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        appStateProvider.overrideWith(_FakeApp.new),
        dshSessionsProvider.overrideWith(() => _FakeDsh(sessions)),
        conversationProvider.overrideWith2(_FakeConversation.new),
        dshSessionProvider.overrideWith2(_FakeDshSession.new),
        dshModelsProvider.overrideWith((ref) async => const ModelsCatalog(defaultRef: null, routableProviders: [], groups: [])),
        dshPermissionsProvider.overrideWith((ref) async => const DshPermissionCatalog(options: [], defaultPreset: '')),
      ],
      child: const MaterialApp(home: Scaffold(body: AgentsPage())),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('选中机器人默认显示最近对话；头部对话列表图标展开面板并可切换', (tester) async {
    await _pumpPage(tester);
    expect(find.text('消息'), findsOneWidget);
    expect(find.text('alpha'), findsOneWidget);
    expect(find.text('beta'), findsOneWidget);
    expect(find.text('gamma'), findsOneWidget);
    expect(tester.widget<ConversationView>(find.byType(ConversationView)).conversationId, 'c2');

    await tester.tap(find.byTooltip('对话列表'));
    await tester.pumpAndSettle();
    expect(find.byType(ConversationPanel), findsOneWidget);

    await tester.tap(find.descendant(of: find.byType(ConversationPanel), matching: find.text('旧对话')));
    await tester.pumpAndSettle();
    expect(tester.widget<ConversationView>(find.byType(ConversationView)).conversationId, 'c1');

    await tester.tap(find.text('beta'));
    await tester.pumpAndSettle();
    expect(tester.widget<ConversationView>(find.byType(ConversationView)).conversationId, 'c3');

    await tester.tap(find.text('gamma'));
    await tester.pumpAndSettle();
    expect(find.byType(ConversationView), findsNothing);
    expect(find.byType(EmptyChat), findsOneWidget);
    expect(find.text('机器人操作'), findsOneWidget);
  });

  testWidgets('机器人没有外部对话时默认显示同目录的 DSH 会话', (tester) async {
    await _pumpPage(tester, sessions: const [_dshSession]);
    expect(find.byType(DshSessionView), findsNothing);
    expect(find.byType(ConversationView), findsOneWidget);

    await tester.tap(find.text('gamma'));
    await tester.pumpAndSettle();
    expect(find.byType(ConversationView), findsNothing);
    expect(tester.widget<DshSessionView>(find.byType(DshSessionView)).sessionId, 's-gamma-123456');
  });

  testWidgets('主侧栏可收起：底部按钮收起、会话头部按钮展开；空态在内容区左上角展开；偏好持久化', (tester) async {
    writePref('fleet.sidebarCollapsed', '0');
    await _pumpPage(tester);
    // 展开态：底部 + 会话头部各一个收起按钮，点底部的
    expect(find.byTooltip('收起侧栏'), findsNWidgets(2));

    await tester.tap(find.byTooltip('收起侧栏').first);
    await tester.pumpAndSettle();
    expect(find.text('消息'), findsNothing);
    expect(find.text('alpha'), findsNothing);
    expect(find.byType(ConversationView), findsOneWidget);
    expect(find.byTooltip('展开侧栏'), findsOneWidget);
    expect(readPref('fleet.sidebarCollapsed'), '1');
    // 展开按钮在会话头部行最左（标题胶囊之前）
    expect(tester.getCenter(find.byTooltip('展开侧栏')).dx, lessThan(tester.getCenter(find.text('最近对话')).dx));

    await tester.tap(find.byTooltip('展开侧栏'));
    await tester.pumpAndSettle();
    expect(find.text('消息'), findsOneWidget);
    // 展开后：底部与会话头部各一个收起按钮
    expect(find.byTooltip('收起侧栏'), findsNWidgets(2));

    // 空态没有会话头部：收起后由内容区左上角的按钮展开
    await tester.tap(find.text('gamma'));
    await tester.pumpAndSettle();
    expect(find.byType(EmptyChat), findsOneWidget);
    await tester.tap(find.byTooltip('收起侧栏'));
    await tester.pumpAndSettle();
    expect(find.byTooltip('展开侧栏'), findsOneWidget);
    await tester.tap(find.byTooltip('展开侧栏'));
    await tester.pumpAndSettle();
    expect(find.text('消息'), findsOneWidget);
    expect(find.byType(EmptyChat), findsOneWidget);
    expect(readPref('fleet.sidebarCollapsed'), '0');
  });
}
