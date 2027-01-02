import 'package:fleet/client/dto.dart';
import 'package:fleet/client/prefs.dart';
import 'package:fleet/client/sse.dart';
import 'package:fleet/state/app_state.dart';
import 'package:fleet/state/conversation.dart';
import 'package:fleet/state/devices_state.dart';
import 'package:fleet/state/dsh_state.dart';
import 'package:fleet/state/session_selection.dart';
import 'package:fleet/state/settings_state.dart';
import 'package:fleet/state/shell_nav.dart';
import 'package:fleet/state/timeline.dart';
import 'package:fleet/ui/agents/list/agents_sidebar.dart';
import 'package:fleet/ui/agents/detail/detail_panel.dart';
import 'package:fleet/ui/agents/detail/detail_panel_frame.dart' show DetailPanelHeader;
import 'package:fleet/ui/common/widgets.dart' show StatusDot, StatusTone;
import 'package:fleet/ui/shell/app_rail.dart';
import 'package:fleet/ui/agents/list/conversation_list_column.dart';
import 'package:fleet/ui/shell/sidebar_frame.dart' show agentsSidebarWidth, botColumnWidth, sidebarWidth;
import 'package:fleet/ui/shell/title_bar.dart';
import 'package:fleet/ui/shell/workbench.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

const _alpha = WorkspaceRecord(id: 'w1', path: '/Users/me/alpha', name: 'alpha', addedAt: '2026-12-01T00:00:00.000Z');
const _beta = WorkspaceRecord(id: 'w2', path: '/Users/me/beta', name: 'beta', addedAt: '2026-12-02T00:00:00.000Z');

const _idle = ConversationRecord(
  id: 'c1',
  workspaceId: 'w1',
  agentId: 'claude-code',
  kind: 'claude-code',
  title: '修一个 bug',
  createdAt: '2026-12-28T01:00:00.000Z',
  updatedAt: '2026-12-28T03:00:00.000Z',
  status: ConversationStatus.idle,
);
// beta 不是选中机器人：会话列不渲染它，没有呼吸动效，可以 pumpAndSettle
const _running = ConversationRecord(
  id: 'c2',
  workspaceId: 'w2',
  agentId: 'claude-code',
  kind: 'claude-code',
  title: '跑一个任务',
  createdAt: '2026-12-28T01:00:00.000Z',
  updatedAt: '2026-12-28T02:00:00.000Z',
  status: ConversationStatus.running,
);

const _agent = CatalogItem(
  id: 'claude-code',
  kind: 'claude-code',
  label: 'Claude Code',
  available: true,
  permissionModes: ['default', 'plan'],
  efforts: ['low', 'medium', 'high'],
  models: ['opus', 'sonnet'],
  defaultModel: 'sonnet',
);

class _FakeApp extends AppStateController {
  _FakeApp({this.pendingRequests = const {'c1': 2}});

  final Map<String, int> pendingRequests;

  @override
  Future<AgentsState> build() async => AgentsState(
    workspaces: const [_alpha, _beta],
    conversations: const [_idle, _running],
    catalog: const [_agent],
    home: '/Users/me',
    pendingRequests: pendingRequests,
  );
}

class _FakeDsh extends DshStateController {
  @override
  Future<DshState> build() async => const DshState(engine: 'ready', sessions: [], source: 'engine');
}

// 设备目录喂空快照：真 controller 轮询失败时设备页转圈动画会让 pumpAndSettle 永不停
class _FakeDevices extends DevicesController {
  @override
  DevicesState build() => const DevicesState(devices: [], loaded: true);
}

class _FakeDirectory extends AgentDirectoryController {
  @override
  Future<AgentDirectory> build() async => const AgentDirectory(agents: [], userIds: [], builtinIds: ['claude-code']);
}

// 覆盖 build() 不起 SSE；c2 实时态 idle（快照里是 running：标题点应以实时态为准）
const _liveC2 = ConversationRecord(
  id: 'c2',
  workspaceId: 'w2',
  agentId: 'claude-code',
  kind: 'claude-code',
  title: '跑一个任务',
  createdAt: '2026-12-28T01:00:00.000Z',
  updatedAt: '2026-12-28T02:00:00.000Z',
  status: ConversationStatus.idle,
);
const _records = {'c1': _idle, 'c2': _liveC2};

class _FakeConversation extends ConversationController {
  _FakeConversation(super.conversationId);

  @override
  ConversationState? build() =>
      ConversationState(conversation: _records[conversationId], timeline: Timeline(), sseStatus: SseStatus.online);
}

Future<void> _pumpShell(WidgetTester tester, {_FakeApp? app, double width = 1400}) async {
  // 选中项落偏好（进程内内存表），每个用例从「没存过」开始
  writePref('fleet.selection', '');
  tester.view.physicalSize = Size(width, 900);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  await tester.pumpWidget(
    ProviderScope(
      key: UniqueKey(),
      overrides: [
        appStateProvider.overrideWith(() => app ?? _FakeApp()),
        dshStateProvider.overrideWith(_FakeDsh.new),
        devicesProvider.overrideWith(_FakeDevices.new),
        agentDirectoryProvider.overrideWith(_FakeDirectory.new),
        conversationProvider.overrideWith2(_FakeConversation.new),
        dshModelsProvider.overrideWith(
          (ref) async => const ModelsCatalog(defaultRef: null, routableProviders: [], groups: []),
        ),
        dshPermissionsProvider.overrideWith((ref) async => const DshPermissionCatalog(options: [], defaultPreset: '')),
      ],
      child: const MaterialApp(home: WorkbenchShell()),
    ),
  );
  await tester.pumpAndSettle();
}

Finder inBar(String tooltip) => find.descendant(of: find.byType(TitleBar), matching: find.byTooltip(tooltip));

Finder inBarText(String text) => find.descendant(of: find.byType(TitleBar), matching: find.text(text));

Finder titleText() => find.descendant(of: find.byKey(const Key('session-title')), matching: find.byType(Text));

ShellPage pageOf(WidgetTester tester) =>
    ProviderScope.containerOf(tester.element(find.byType(WorkbenchShell))).read(shellPageProvider);

void main() {
  testWidgets('图标栏「工作台」/「设置」切页：标题栏随之换胶囊，[+] 与操作菜单只在工作台', (tester) async {
    await _pumpShell(tester);
    expect(pageOf(tester), ShellPage.agents);
    expect(find.byType(AppRail), findsOneWidget);
    expect(find.byType(AgentsSidebar), findsOneWidget);
    expect(tester.widget<Text>(titleText()).data, '修一个 bug');
    expect(inBar('新建对话'), findsOneWidget);
    expect(inBar('对话操作'), findsOneWidget);

    await tester.tap(find.byTooltip('设置'));
    await tester.pumpAndSettle();
    expect(pageOf(tester), ShellPage.settings);
    expect(find.text('Agent 目录'), findsOneWidget);
    expect(tester.widget<Text>(titleText()).data, '设置');
    expect(inBar('新建对话'), findsNothing);
    expect(inBar('对话操作'), findsNothing);

    await tester.tap(find.byTooltip('工作台'));
    await tester.pumpAndSettle();
    expect(pageOf(tester), ShellPage.agents);
    expect(tester.widget<Text>(titleText()).data, '修一个 bug');
    expect(find.text('Agent 目录'), findsNothing);
  });

  testWidgets('「收起侧栏」：两页侧栏都隐藏、偏好落盘、图标栏与应用名开关、按钮翻转', (tester) async {
    await _pumpShell(tester);
    expect(find.text('dsh-fleet'), findsOneWidget);
    await tester.tap(inBar('收起侧栏'));
    await tester.pumpAndSettle();
    expect(find.byType(AgentsSidebar), findsNothing);
    expect(find.byType(AppRail), findsOneWidget);
    expect(find.text('dsh-fleet'), findsNothing);
    expect(readPref('fleet.sidebarCollapsed'), '1');
    expect(inBar('展开侧栏'), findsOneWidget);

    await tester.tap(find.byTooltip('设置'));
    await tester.pumpAndSettle();
    // 分区菜单「外观」在设置页侧栏里，内容区不渲染
    expect(find.text('外观'), findsNothing);
    expect(find.text('Agent 目录'), findsOneWidget);

    await tester.tap(inBar('展开侧栏'));
    await tester.pumpAndSettle();
    expect(readPref('fleet.sidebarCollapsed'), '0');
    expect(find.text('外观'), findsOneWidget);
    await tester.tap(find.byTooltip('工作台'));
    await tester.pumpAndSettle();
    expect(find.byType(AgentsSidebar), findsOneWidget);
    expect(find.text('dsh-fleet'), findsOneWidget);
  });

  testWidgets('头部与下方对齐：会话列默认收起；展开后两列并排、标题胶囊跟随侧栏右边线', (tester) async {
    writePref('fleet.conversationColumnCollapsed', '1');
    writePref('fleet.sidebarCollapsed', '0');
    await _pumpShell(tester);
    var sidebar = tester.getRect(find.byType(AgentsSidebar));
    expect(sidebar.left, railWidth + 1);
    expect(sidebar.right, railWidth + 1 + botColumnWidth);
    expect(sidebar.top, titleBarHeight);
    expect(find.byType(ConversationListColumn), findsNothing);
    var tab = tester.getRect(find.byKey(const Key('session-title')));
    expect(tab.left, sidebar.right + 1 + 8);
    expect(tab.center.dy, tester.getCenter(inBar('收起侧栏')).dy);
    expect(tester.getRect(find.text('dsh-fleet')).right, lessThan(sidebar.right));
    expect(find.byTooltip('展开会话列表'), findsOneWidget);

    // 点机器人列头的「展开会话列表」：会话列出现在机器人列右侧，偏好落盘
    await tester.tap(find.byTooltip('展开会话列表'));
    await tester.pumpAndSettle();
    expect(readPref('fleet.conversationColumnCollapsed'), '0');
    sidebar = tester.getRect(find.byType(AgentsSidebar));
    expect(sidebar.right, railWidth + 1 + agentsSidebarWidth(false));
    final conversationColumn = tester.getRect(find.byType(ConversationListColumn));
    expect(conversationColumn.left, sidebar.left + botColumnWidth + 1);
    expect(conversationColumn.width, sidebarWidth);
    expect(conversationColumn.top, titleBarHeight);
    tab = tester.getRect(find.byKey(const Key('session-title')));
    expect(tab.left, sidebar.right + 1 + 8);
    expect(tab.center.dy, tester.getCenter(inBar('收起侧栏')).dy);
    expect(find.byTooltip('收起会话列表'), findsOneWidget);
    // 头部里的分隔线与下方侧栏分隔线在同一条 x 上（面板默认停靠时还多一道面板分隔线，只查必须包含的）
    final dividers = [
      for (final element in tester.elementList(find.byType(VerticalDivider)))
        tester.getRect(find.byElementPredicate((candidate) => identical(candidate, element))).left,
    ];
    expect(dividers, containsAll([sidebar.right, sidebar.left - 1]));

    // 点会话列头的「收起会话列表」：会话列消失，偏好落盘
    await tester.tap(find.byTooltip('收起会话列表'));
    await tester.pumpAndSettle();
    expect(readPref('fleet.conversationColumnCollapsed'), '1');
    expect(find.byType(ConversationListColumn), findsNothing);
    expect(find.byTooltip('展开会话列表'), findsOneWidget);
    writePref('fleet.conversationColumnCollapsed', '0');
  });

  testWidgets('面板默认展开停靠：头部在标题栏行、与下方面板同宽对齐；面板体紧接标题栏且不再有自己的标题行', (tester) async {
    await _pumpShell(tester);
    expect(inBar('对话详情面板'), findsNothing);
    final panel = tester.getRect(find.byType(DetailPanel));
    final header = tester.getRect(find.byType(DetailPanelHeader));
    expect(panel.top, titleBarHeight);
    expect(header.top, 0);
    // 头部左缘与下方面板左缘同 x，各自的分隔线也同 x
    expect(header.left, panel.left);
    expect(header.width, panel.width);
    expect(find.descendant(of: find.byType(DetailPanel), matching: find.text('对话详情')), findsNothing);
    expect(inBarText('对话详情'), findsOneWidget);
    expect(tester.getRect(inBar('关闭详情面板')).right, 1400 - 6);
    expect(tester.getCenter(inBar('关闭详情面板')).dy, tester.getCenter(inBar('收起侧栏')).dy);
    expect(tester.getRect(inBar('对话操作')).right, lessThanOrEqualTo(panel.left - 1));

    await tester.tap(inBar('关闭详情面板'));
    await tester.pumpAndSettle();
    expect(find.byType(DetailPanel), findsNothing);
    expect(inBarText('对话详情'), findsNothing);
    expect(inBar('对话详情面板'), findsOneWidget);

    await tester.tap(inBar('对话详情面板'));
    await tester.pumpAndSettle();
    expect(find.byType(DetailPanel), findsOneWidget);
    expect(inBar('关闭详情面板'), findsOneWidget);
  });

  testWidgets('状态栏：本机工作台常显；运行中 / 待确认计数有才显示', (tester) async {
    await _pumpShell(tester);
    expect(find.text('本机工作台 · 监听 127.0.0.1'), findsOneWidget);
    expect(find.text('运行中 1'), findsOneWidget);
    expect(find.text('待确认 2'), findsOneWidget);

    await _pumpShell(tester, app: _FakeApp(pendingRequests: const {}));
    expect(find.text('运行中 1'), findsOneWidget);
    expect(find.text('待确认 2'), findsNothing);
  });

  testWidgets('标题胶囊状态点以选中对话的实时状态为准（快照 running、实时 idle）', (tester) async {
    await _pumpShell(tester);
    Finder dot() => find.descendant(of: find.byKey(const Key('session-title')), matching: find.byType(StatusDot));
    expect(tester.widget<StatusDot>(dot()).tone, StatusTone.muted);
    final container = ProviderScope.containerOf(tester.element(find.byType(WorkbenchShell)));
    container.read(sessionSelectionProvider.notifier).selectConversation('c2');
    await tester.pumpAndSettle();
    expect(tester.widget<Text>(titleText()).data, '跑一个任务');
    expect(tester.widget<StatusDot>(dot()).tone, StatusTone.muted);
  });
}
