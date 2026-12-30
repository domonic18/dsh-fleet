import 'package:fleet/client/dto.dart';
import 'package:fleet/client/prefs.dart';
import 'package:fleet/client/sse.dart';
import 'package:fleet/state/app_state.dart';
import 'package:fleet/state/agent_models.dart';
import 'package:fleet/state/conversation.dart';
import 'package:fleet/state/detail_panel.dart';
import 'package:fleet/state/dsh_state.dart';
import 'package:fleet/state/session_selection.dart';
import 'package:fleet/state/shell_nav.dart';
import 'package:fleet/state/timeline.dart';
import 'package:fleet/ui/agents/detail_panel.dart' show detailPanelMinWidth;
import 'package:fleet/ui/common/widgets.dart' show StatusDot;
import 'package:fleet/ui/shell/app_rail.dart' show railWidth;
import 'package:fleet/ui/shell/title_bar.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

const _alpha = WorkspaceRecord(id: 'w1', path: '/Users/me/alpha', name: 'alpha', addedAt: '2026-12-01T00:00:00.000Z');

const _claude = ConversationRecord(
  id: 'c1',
  workspaceId: 'w1',
  agentId: 'claude-code',
  kind: 'claude-code',
  title: '修一个 bug',
  createdAt: '2026-12-28T00:00:00.000Z',
  updatedAt: '2026-12-28T03:00:00.000Z',
  status: 'idle',
);
// ACP：不消费模型，标题栏无模型胶囊
const _acp = ConversationRecord(
  id: 'c2',
  workspaceId: 'w1',
  agentId: 'mine',
  kind: 'acp',
  title: 'ACP 对话',
  createdAt: '2026-12-28T00:00:00.000Z',
  updatedAt: '2026-12-28T02:00:00.000Z',
  status: 'idle',
);

const _catalog = [
  CatalogItem(id: 'claude-code', kind: 'claude-code', label: 'Claude Code', available: true, permissionModes: [], efforts: [], models: ['opus', 'sonnet'], defaultModel: 'sonnet'),
  CatalogItem(id: 'mine', kind: 'acp', label: 'Mine', available: true, permissionModes: [], efforts: []),
];

class _FakeApp extends AppStateNotifier {
  _FakeApp();
  var conversations = <ConversationRecord>[_claude, _acp];
  final configured = <String>[];
  final renamed = <String>[];
  final deleted = <String>[];

  @override
  Future<AgentsState> build() async => AgentsState(workspaces: const [_alpha], conversations: conversations, catalog: _catalog, home: '/Users/me');

  void setConversations(List<ConversationRecord> next) {
    conversations = next;
    state = AsyncData(AgentsState(workspaces: const [_alpha], conversations: next, catalog: _catalog, home: '/Users/me'));
  }

  @override
  Future<void> configureConversation(String conversationId, {String? model, String? permissionMode, String? effort}) async {
    configured.add(model ?? '');
    setConversations([
      for (final item in conversations)
        if (item.id == conversationId) ConversationRecord(id: item.id, workspaceId: item.workspaceId, agentId: item.agentId, kind: item.kind, title: item.title, createdAt: item.createdAt, updatedAt: item.updatedAt, status: item.status, model: model == '' ? null : (model ?? item.model)) else item,
    ]);
  }

  @override
  Future<void> renameConversation(String conversationId, String title) async {
    renamed.add(title);
  }

  @override
  Future<void> deleteConversation(String conversationId) async {
    deleted.add(conversationId);
    setConversations([for (final item in conversations) if (item.id != conversationId) item]);
  }

  @override
  Future<void> restoreConversation(String conversationId) async {
    setConversations([...conversations, _claude]);
  }
}

class _FakeDsh extends DshSessionsNotifier {
  _FakeDsh();

  @override
  Future<DshState> build() async => const DshState(engine: 'ready', sessions: [], source: 'engine');
}

final _records = {'c1': _claude, 'c2': _acp};

// 覆盖 build() 不起 SSE；标题优先级由用例改写 live 态
class _FakeConversation extends ConversationController {
  _FakeConversation(super.conversationId);

  @override
  ConversationState? build() => ConversationState(conversation: _records[conversationId], timeline: Timeline(), sseStatus: SseStatus.online);
}

class _LiveController extends ConversationController {
  _LiveController(super.conversationId);

  static ConversationState? live;

  @override
  ConversationState? build() => live;
}

// 模型目录（claude 静态 + codex 探测在真实 provider 里）：测试直接给
final _fakeModels = agentModelsProvider.overrideWith((ref, _) async => const [AgentModel(id: 'opus'), AgentModel(id: 'sonnet')]);

// 标题栏与页面区同宽（这里直接给外壳下页面区的宽），panelFits 按它算
Future<void> _pumpBar(WidgetTester tester, {required double width, _FakeApp? app, bool live = false}) async {
  tester.view.physicalSize = Size(width, 600);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  final notifier = app ?? _FakeApp();
  await tester.pumpWidget(
    ProviderScope(
      key: UniqueKey(),
      overrides: [
        appStateProvider.overrideWith(() => notifier),
        dshSessionsProvider.overrideWith(_FakeDsh.new),
        live ? conversationProvider.overrideWith2(_LiveController.new) : conversationProvider.overrideWith2(_FakeConversation.new),
        _fakeModels,
      ],
      child: const MaterialApp(
        home: Scaffold(
          body: Column(
            children: [
              TitleBar(),
              Expanded(child: Row(children: [SizedBox(width: railWidth + 1), Expanded(child: AgentsPageStub())])),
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

void main() {
  testWidgets('选中对话：标题胶囊显示实时标题 + 状态点，模型胶囊显示生效模型，[+] 与操作菜单在', (tester) async {
    await _pumpBar(tester, width: 1400);
    expect(titleText(), findsOneWidget);
    expect(tester.widget<Text>(titleText()).data, '修一个 bug');
    expect(find.descendant(of: find.byKey(const Key('session-title')), matching: find.byType(StatusDot)), findsOneWidget);
    expect(find.text('sonnet'), findsOneWidget);
    expect(find.byTooltip('新建对话'), findsOneWidget);
    expect(find.byTooltip('对话操作'), findsOneWidget);
    expect(find.text('dsh-fleet'), findsOneWidget);
  });

  testWidgets('实时标题优先于快照；ACP 对话不显示模型胶囊', (tester) async {
    _LiveController.live = ConversationState(
      conversation: const ConversationRecord(id: 'c2', workspaceId: 'w1', agentId: 'mine', kind: 'acp', title: 'ACP 实时标题', createdAt: '', updatedAt: '', status: 'running'),
      timeline: Timeline(),
      sseStatus: SseStatus.online,
    );
    await _pumpBar(tester, width: 1400, live: true);
    final container = ProviderScope.containerOf(tester.element(find.byType(TitleBar)));
    container.read(sessionSelectionProvider.notifier).selectConversation('c2');
    await tester.pumpAndSettle();
    expect(tester.widget<Text>(titleText()).data, 'ACP 实时标题');
    expect(find.text('sonnet'), findsNothing);
    expect(find.text('dsh-fleet'), findsOneWidget);
    _LiveController.live = null;
  });

  testWidgets('模型胶囊：点开锚定菜单，选模型后写回对话配置', (tester) async {
    await _pumpBar(tester, width: 1400);
    await tester.tap(find.text('sonnet'));
    await tester.pumpAndSettle();
    expect(find.text('模型'), findsOneWidget);
    expect(find.text('切换后自下一条消息起生效'), findsOneWidget);
    // 目录来自 CatalogItem.models（静态），opus 在列
    expect(find.text('opus'), findsOneWidget);
    await tester.tap(find.text('opus'));
    await tester.pumpAndSettle();
    final app = ProviderScope.containerOf(tester.element(find.byType(TitleBar))).read(appStateProvider.notifier) as _FakeApp;
    expect(app.configured, ['opus']);
    expect(find.text('opus'), findsOneWidget);
  });

  testWidgets('操作菜单：重命名 / 详情 / 删除三项分别走对应流程', (tester) async {
    final app = _FakeApp();
    await _pumpBar(tester, width: 1400, app: app);
    await tester.tap(find.byTooltip('对话操作'));
    await tester.pumpAndSettle();
    expect(find.text('重命名'), findsOneWidget);
    expect(find.text('详情'), findsOneWidget);
    expect(find.text('删除对话'), findsOneWidget);

    await tester.tap(find.text('重命名'));
    await tester.pumpAndSettle();
    expect(find.text('重命名对话'), findsOneWidget);
    await tester.enterText(find.descendant(of: find.byType(AlertDialog), matching: find.byType(TextField)), '新名字');
    await tester.tap(find.text('保存'));
    await tester.pumpAndSettle();
    expect(app.renamed, ['新名字']);

    await tester.tap(find.byTooltip('对话操作'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('详情'));
    await tester.pump();
    // 详情弹窗拉快照走 HTTP（仅 Web）：VM 上内容报错，只断言弹窗路由已推入
    expect(tester.takeException(), isA<UnsupportedError>());
    expect(find.byType(ErrorWidget), findsOneWidget);
    Navigator.of(tester.element(find.byType(TitleBar))).pop();
    await tester.pumpAndSettle();
    expect(find.byType(ErrorWidget), findsNothing);

    await tester.tap(find.byTooltip('对话操作'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('删除对话'));
    await tester.pumpAndSettle();
    expect(find.textContaining('确定删除「修一个 bug」'), findsOneWidget);
    await tester.tap(find.widgetWithText(FilledButton, '删除'));
    await tester.pumpAndSettle();
    expect(app.deleted, ['c1']);
    // 删除后选中态回落到同机器人其余对话里最近的
    expect(tester.widget<Text>(titleText()).data, 'ACP 对话');
  });

  testWidgets('详情面板开关：面板开着且放得下时隐藏，窄屏或没开时显示', (tester) async {
    final fits = detailPanelMinWidth + railWidth + 1;
    await _pumpBar(tester, width: fits);
    expect(find.byTooltip('对话详情面板'), findsOneWidget);
    final container = ProviderScope.containerOf(tester.element(find.byType(TitleBar)));
    container.read(detailPanelProvider.notifier).toggle();
    await tester.pumpAndSettle();
    expect(find.byTooltip('对话详情面板'), findsNothing);

    await _pumpBar(tester, width: fits - 1);
    expect(find.byTooltip('对话详情面板'), findsOneWidget);
  });

  testWidgets('没有选中机器人时标题为空、无状态点、无操作菜单，[+] 仍在', (tester) async {
    final app = _FakeApp();
    await _pumpBar(tester, width: 1400, app: app);
    app.setConversations(const []);
    final container = ProviderScope.containerOf(tester.element(find.byType(TitleBar)));
    container.read(sessionSelectionProvider.notifier).select(workspaceId: 'gone', conversationId: null, sessionId: null);
    await tester.pumpAndSettle();
    // 有机器人（w1 仍是首个）→ 机器人名
    expect(tester.widget<Text>(titleText()).data, 'alpha');
    expect(find.descendant(of: find.byKey(const Key('session-title')), matching: find.byType(StatusDot)), findsNothing);
    expect(find.byTooltip('对话操作'), findsNothing);
    expect(find.byTooltip('新建对话'), findsOneWidget);
  });

  testWidgets('侧栏收起时隐藏应用名；设置页标题「设置」无 [+] 无操作', (tester) async {
    writePref('fleet.sidebarCollapsed', '1');
    await _pumpBar(tester, width: 1400);
    expect(find.text('dsh-fleet'), findsNothing);
    expect(find.byTooltip('收起侧栏'), findsNothing);
    expect(find.byTooltip('展开侧栏'), findsOneWidget);
    writePref('fleet.sidebarCollapsed', '0');

    await _pumpBar(tester, width: 1400);
    final container = ProviderScope.containerOf(tester.element(find.byType(TitleBar)));
    container.read(shellPageProvider.notifier).select(shellPageSettings);
    await tester.pumpAndSettle();
    expect(tester.widget<Text>(titleText()).data, '设置');
    expect(find.byTooltip('新建对话'), findsNothing);
    expect(find.byTooltip('对话操作'), findsNothing);
  });
}
