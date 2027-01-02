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
import 'package:fleet/state/timeline.dart';
import 'package:fleet/ui/agents/agents_page.dart';
import 'package:fleet/ui/agents/list/agents_sidebar.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

const apAlpha = WorkspaceRecord(id: 'w1', path: '/Users/me/alpha', name: 'alpha', addedAt: '2026-12-01T00:00:00.000Z');
const apBeta = WorkspaceRecord(id: 'w2', path: '/Users/me/beta', name: 'beta', addedAt: '2026-12-02T00:00:00.000Z');
const apGamma = WorkspaceRecord(id: 'w3', path: '/Users/me/gamma', name: 'gamma', addedAt: '2026-12-03T00:00:00.000Z');

const apC1 = ConversationRecord(
  id: 'c1',
  workspaceId: 'w1',
  agentId: 'claude-code',
  kind: 'claude-code',
  title: '旧对话',
  createdAt: '2026-12-28T00:00:00.000Z',
  updatedAt: '2026-12-28T01:00:00.000Z',
  status: ConversationStatus.idle,
);
const apC2 = ConversationRecord(
  id: 'c2',
  workspaceId: 'w1',
  agentId: 'claude-code',
  kind: 'claude-code',
  title: '最近对话',
  createdAt: '2026-12-28T00:00:00.000Z',
  updatedAt: '2026-12-28T03:00:00.000Z',
  status: ConversationStatus.idle,
);
const apC3 = ConversationRecord(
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
const apDraft = ConversationRecord(
  id: 'c-draft',
  workspaceId: 'w1',
  agentId: 'claude-code',
  kind: 'claude-code',
  title: '',
  createdAt: '2026-12-28T00:00:00.000Z',
  updatedAt: '2026-12-28T05:00:00.000Z',
  status: ConversationStatus.idle,
);

const apAgent = CatalogItem(
  id: 'claude-code',
  kind: 'claude-code',
  label: 'Claude Code',
  available: true,
  permissionModes: ['default', 'plan'],
  efforts: ['low', 'medium', 'high'],
  defaultModel: 'sonnet',
  defaultPermissionMode: 'plan',
);

const apDshSession = SessionSummary(sessionId: 's-gamma-123456', cwd: '/Users/me/gamma/', title: 'Gamma 会话');

class PageFakeApp extends AppStateController {
  PageFakeApp();
  var conversations = <ConversationRecord>[apC1, apC2, apC3, apDraft];
  final deleted = <String>[];

  @override
  Future<AgentsState> build() async => AgentsState(
    workspaces: const [apAlpha, apBeta, apGamma],
    conversations: conversations,
    catalog: const [apAgent],
    home: '/Users/me',
  );

  void setConversations(List<ConversationRecord> next) {
    conversations = next;
    state = AsyncData(
      AgentsState(
        workspaces: const [apAlpha, apBeta, apGamma],
        conversations: next,
        catalog: const [apAgent],
        home: '/Users/me',
      ),
    );
  }

  @override
  Future<void> deleteConversation(String conversationId) async {
    deleted.add(conversationId);
    setConversations([
      for (final item in conversations)
        if (item.id != conversationId) item,
    ]);
  }
}

class PageFakeDsh extends DshStateController {
  PageFakeDsh(this._sessions);

  final List<SessionSummary> _sessions;

  @override
  Future<DshState> build() async => DshState(engine: 'ready', sessions: _sessions, source: 'engine');
}

final apRecords = {'c1': apC1, 'c2': apC2, 'c3': apC3, 'c-draft': apDraft};

// 覆盖 build() 不起 SSE
class PageFakeConversation extends ConversationController {
  PageFakeConversation(super.conversationId);

  @override
  ConversationState? build() =>
      ConversationState(conversation: apRecords[conversationId], timeline: Timeline(), sseStatus: SseStatus.online);
}

class PageFakeDshSession extends DshSessionController {
  PageFakeDshSession(super.sessionId);

  @override
  DshSessionState? build() => DshSessionState(
    projection: const DshProjection(
      entries: [],
      running: false,
      title: 'Gamma 会话',
      workingDirectory: '/Users/me/gamma',
    ),
    sseStatus: SseStatus.online,
  );
}

// conversationCollapsed：null = 模拟首次打开（不设偏好，走默认值 = 收起）；默认展开便于点会话列里的行
Future<PageFakeApp> apPumpPage(
  WidgetTester tester, {
  List<SessionSummary> sessions = const [],
  PageFakeApp? app,
  bool? conversationCollapsed = false,
}) async {
  writePref(
    'fleet.conversationColumnCollapsed',
    conversationCollapsed == null ? '' : (conversationCollapsed ? '1' : '0'),
  );
  // 选中项落偏好（进程内内存表），每个用例从「没存过」开始
  writePref('fleet.selection', '');
  tester.view.physicalSize = const Size(1400, 900);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  final notifier = app ?? PageFakeApp();
  await tester.pumpWidget(
    ProviderScope(
      // 同一测试里二次 pumpWidget 换偏好：不带 key 会复用旧容器
      key: UniqueKey(),
      overrides: [
        appStateProvider.overrideWith(() => notifier),
        dshStateProvider.overrideWith(() => PageFakeDsh(sessions)),
        conversationProvider.overrideWith2(PageFakeConversation.new),
        dshSessionProvider.overrideWith2(PageFakeDshSession.new),
        dshModelsProvider.overrideWith(
          (ref) async => const ModelsCatalog(defaultRef: null, routableProviders: [], groups: []),
        ),
        dshPermissionsProvider.overrideWith((ref) async => const DshPermissionCatalog(options: [], defaultPreset: '')),
        fileTreeProvider.overrideWith(
          (ref, path) async => FileTreeListing(path: path, entries: const [], truncated: false),
        ),
        gitStatusProvider.overrideWith((ref, path) async => const GitUnavailable(reason: 'not-repository')),
        fileFindProvider.overrideWith((ref, args) async => const FileFindListing(paths: [], truncated: false)),
        fileContentProvider.overrideWith(
          (ref, path) async =>
              TextFileContent(path: path, name: 'README.md', size: 3, mtime: 0, text: '# a', truncated: false),
        ),
      ],
      child: const MaterialApp(home: Scaffold(body: AgentsPage())),
    ),
  );
  await tester.pumpAndSettle();
  return notifier;
}

Finder inSidebar(String text) => find.descendant(of: find.byType(AgentsSidebar), matching: find.text(text));
