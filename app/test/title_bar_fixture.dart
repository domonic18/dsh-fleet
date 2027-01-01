import 'package:fleet/client/dto.dart';
import 'package:fleet/client/prefs.dart';
import 'package:fleet/client/sse.dart';
import 'package:fleet/state/agent_models.dart';
import 'package:fleet/state/app_state.dart';
import 'package:fleet/state/conversation.dart';
import 'package:fleet/state/dsh_state.dart';
import 'package:fleet/state/session_selection.dart';
import 'package:fleet/state/timeline.dart';
import 'package:fleet/ui/shell/app_rail.dart' show railWidth;
import 'package:fleet/ui/shell/title_bar.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

// 标题栏单测共用夹具：一个机器人 alphaWorkspace、两条对话（c1 claude / c2 ACP），不起 SSE、不连 HTTP
const alphaWorkspace = WorkspaceRecord(
  id: 'w1',
  path: '/Users/me/alpha',
  name: 'alpha',
  addedAt: '2026-12-01T00:00:00.000Z',
);

const claudeConversation = ConversationRecord(
  id: 'c1',
  workspaceId: 'w1',
  agentId: 'claude-code',
  kind: 'claude-code',
  title: '修一个 bug',
  createdAt: '2026-12-28T00:00:00.000Z',
  updatedAt: '2026-12-28T03:00:00.000Z',
  status: ConversationStatus.idle,
);
// ACP：不消费模型，标题栏无模型胶囊
const acpConversation = ConversationRecord(
  id: 'c2',
  workspaceId: 'w1',
  agentId: 'mine',
  kind: 'acp',
  title: 'ACP 对话',
  createdAt: '2026-12-28T00:00:00.000Z',
  updatedAt: '2026-12-28T02:00:00.000Z',
  status: ConversationStatus.idle,
);

const titleBarCatalog = [
  CatalogItem(
    id: 'claude-code',
    kind: 'claude-code',
    label: 'Claude Code',
    available: true,
    permissionModes: [],
    efforts: [],
    models: ['opus', 'sonnet'],
    defaultModel: 'sonnet',
  ),
  CatalogItem(id: 'mine', kind: 'acp', label: 'Mine', available: true, permissionModes: [], efforts: []),
];

class FakeTitleBarApp extends AppStateController {
  FakeTitleBarApp();
  var conversations = <ConversationRecord>[claudeConversation, acpConversation];
  final configured = <String>[];
  final renamed = <String>[];
  final deleted = <String>[];

  @override
  Future<AgentsState> build() async => AgentsState(
    workspaces: const [alphaWorkspace],
    conversations: conversations,
    catalog: titleBarCatalog,
    home: '/Users/me',
  );

  void setConversations(List<ConversationRecord> next) {
    conversations = next;
    state = AsyncData(
      AgentsState(workspaces: const [alphaWorkspace], conversations: next, catalog: titleBarCatalog, home: '/Users/me'),
    );
  }

  @override
  Future<void> configureConversation(
    String conversationId, {
    String? model,
    String? permissionMode,
    String? effort,
  }) async {
    configured.add(model ?? '');
    setConversations([
      for (final item in conversations)
        if (item.id == conversationId)
          ConversationRecord(
            id: item.id,
            workspaceId: item.workspaceId,
            agentId: item.agentId,
            kind: item.kind,
            title: item.title,
            createdAt: item.createdAt,
            updatedAt: item.updatedAt,
            status: item.status,
            model: model == '' ? null : (model ?? item.model),
          )
        else
          item,
    ]);
  }

  @override
  Future<void> renameConversation(String conversationId, String title) async {
    renamed.add(title);
  }

  @override
  Future<void> deleteConversation(String conversationId) async {
    deleted.add(conversationId);
    setConversations([
      for (final item in conversations)
        if (item.id != conversationId) item,
    ]);
  }

  @override
  Future<void> restoreConversation(String conversationId) async {
    setConversations([...conversations, claudeConversation]);
  }
}

class FakeTitleBarDsh extends DshStateController {
  FakeTitleBarDsh();

  @override
  Future<DshState> build() async => const DshState(engine: 'ready', sessions: [], source: 'engine');
}

final _records = {'c1': claudeConversation, 'c2': acpConversation};

// 覆盖 build() 不起 SSE；标题优先级由用例改写 live 态
class FakeTitleBarController extends ConversationController {
  FakeTitleBarController(super.conversationId);

  @override
  ConversationState? build() =>
      ConversationState(conversation: _records[conversationId], timeline: Timeline(), sseStatus: SseStatus.online);
}

class LiveTitleBarController extends ConversationController {
  LiveTitleBarController(super.conversationId);

  static ConversationState? live;

  @override
  ConversationState? build() => live;
}

// 模型目录（claude 静态 + codex 探测在真实 provider 里）：测试直接给
final fakeTitleBarModels = agentModelsProvider.overrideWith(
  (ref, _) async => const [AgentModel(id: 'opus'), AgentModel(id: 'sonnet')],
);

// 标题栏与页面区同宽（这里直接给外壳下页面区的宽），panelFits 按它算
Future<void> pumpTitleBar(
  WidgetTester tester, {
  required double width,
  FakeTitleBarApp? app,
  bool live = false,
  List<Override> overrides = const [],
}) async {
  // 选中项落偏好（进程内内存表），每个用例从「没存过」开始
  writePref('fleet.selection', '');
  tester.view.physicalSize = Size(width, 600);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  final notifier = app ?? FakeTitleBarApp();
  await tester.pumpWidget(
    ProviderScope(
      key: UniqueKey(),
      overrides: [
        appStateProvider.overrideWith(() => notifier),
        dshStateProvider.overrideWith(FakeTitleBarDsh.new),
        live
            ? conversationProvider.overrideWith2(LiveTitleBarController.new)
            : conversationProvider.overrideWith2(FakeTitleBarController.new),
        fakeTitleBarModels,
        ...overrides,
      ],
      child: const MaterialApp(
        home: Scaffold(
          body: Column(
            children: [
              TitleBar(),
              Expanded(
                child: Row(
                  children: [
                    SizedBox(width: railWidth + 1),
                    Expanded(child: AgentsPageStub()),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

class AgentsPageStub extends ConsumerWidget {
  const AgentsPageStub({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    ref.watch(effectiveSelectionProvider);
    return const SizedBox.expand();
  }
}

Finder titleText() => find.descendant(of: find.byKey(const Key('session-title')), matching: find.byType(Text));
