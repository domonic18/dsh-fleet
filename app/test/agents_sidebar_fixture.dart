// 侧栏测试共用夹具：假目录 / 假 DSH / 假设备目录 + pumpSidebar
import 'package:fleet/client/dto.dart';
import 'package:fleet/client/dto_devices.dart';
import 'package:fleet/client/prefs.dart';
import 'package:fleet/client/sse.dart';
import 'package:fleet/state/app_state.dart';
import 'package:fleet/state/conversation.dart';
import 'package:fleet/state/devices_state.dart';
import 'package:fleet/state/dsh_state.dart';
import 'package:fleet/state/session_selection.dart';
import 'package:fleet/state/timeline.dart';
import 'package:fleet/ui/agents/list/agents_sidebar.dart';
import 'package:fleet/ui/agents/list/bot_row.dart';
import 'package:fleet/ui/agents/list/conversation_list_column.dart';
import 'package:fleet/ui/shell/sidebar_frame.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

// 覆盖 build() 不起 SSE：选中行会 watch conversationProvider
class LiveController extends ConversationController {
  LiveController(super.conversationId);

  @override
  ConversationState? build() =>
      ConversationState(conversation: null, timeline: Timeline(), sseStatus: SseStatus.online);
}

class FakeApp extends AppStateController {
  FakeApp(this.data);

  final AgentsState data;

  @override
  Future<AgentsState> build() async => data;
}

class FakeDsh extends DshStateController {
  FakeDsh(this.sessions);

  final List<SessionSummary> sessions;

  @override
  Future<DshState> build() async => DshState(engine: 'ready', sessions: sessions, source: 'engine');
}

const bot = WorkspaceRecord(id: 'w1', path: '/Users/me/alpha', name: 'alpha', addedAt: '2026-12-01T00:00:00.000Z');
const other = WorkspaceRecord(id: 'w2', path: '/Users/me/beta', name: 'beta', addedAt: '2026-12-02T00:00:00.000Z');

const idle = ConversationRecord(
  id: 'c1',
  workspaceId: 'w1',
  agentId: 'claude-code',
  kind: 'claude-code',
  title: '修一个 bug',
  preview: '已经修好了',
  createdAt: '2026-12-28T01:00:00.000Z',
  updatedAt: '2026-12-28T02:00:00.000Z',
  status: ConversationStatus.idle,
  lastSeenAt: '2026-12-28T03:00:00.000Z',
);

const running = ConversationRecord(
  id: 'c2',
  workspaceId: 'w2',
  agentId: 'codex',
  kind: 'codex',
  title: '跑一个任务',
  preview: '正在执行',
  createdAt: '2026-12-28T01:00:00.000Z',
  updatedAt: '2026-12-28T03:00:00.000Z',
  status: ConversationStatus.running,
);

const session = SessionSummary(sessionId: 's1', cwd: '/Users/me/alpha', title: 'DSH 会话');
const session2 = SessionSummary(sessionId: 's2', cwd: '/Users/me/alpha', title: '另一个会话');

class FakeDevices extends DevicesController {
  FakeDevices(this.devices);

  final List<DeviceView> devices;

  @override
  DevicesState build() => DevicesState(devices: devices, loaded: true);
}

const remoteBot = WorkspaceRecord(
  id: 'w3',
  path: '/srv/gamma',
  name: 'gamma',
  addedAt: '2026-12-03T00:00:00.000Z',
  deviceId: 'dev1',
  deviceName: 'GPU 盒子',
);
const offlineBot = WorkspaceRecord(
  id: 'w4',
  path: '/srv/delta',
  name: 'delta',
  addedAt: '2026-12-04T00:00:00.000Z',
  deviceId: 'dev2',
  deviceName: '旧机器',
);

const devices = [
  DeviceView(
    id: 'dev1',
    name: 'GPU 盒子',
    sshHost: 'gpu-box',
    remoteDir: '/srv',
    addedAt: '2026-12-03T00:00:00.000Z',
    status: DeviceStatus.online,
  ),
  DeviceView(
    id: 'dev2',
    name: '旧机器',
    sshHost: 'old-box',
    remoteDir: '/srv',
    addedAt: '2026-12-04T00:00:00.000Z',
    status: DeviceStatus.offline,
  ),
];

const catalog = [
  CatalogItem(
    id: 'claude-code',
    kind: 'claude-code',
    label: 'Claude Code',
    available: true,
    permissionModes: [],
    efforts: [],
  ),
  CatalogItem(id: 'codex', kind: 'codex', label: 'Codex', available: true, permissionModes: [], efforts: []),
];

/// 侧栏自己读 Riverpod：这里只喂目录快照与 DSH 会话目录；selected* 直接写进选中态
Future<ProviderContainer> pumpSidebar(
  WidgetTester tester, {
  List<WorkspaceRecord> workspaces = const [bot, other],
  List<ConversationRecord> conversations = const [idle, running],
  List<SessionSummary> dshSessions = const [session, session2],
  Map<String, int> pendingRequests = const {},
  String? selectedWorkspaceId = 'w1',
  String? selectedConversationId,
  String? selectedSessionId,
  void Function(String workspaceId)? onCreateConversation,
  void Function(String? deviceId)? onAddBot,
  List<DeviceView> devices = const [],
  bool conversationCollapsed = false,
}) async {
  writePref('fleet.conversationColumnCollapsed', conversationCollapsed ? '1' : '0');
  // 选中项落偏好（进程内内存表），每个用例从「没存过」开始
  writePref('fleet.selection', '');
  await tester.pumpWidget(
    ProviderScope(
      // 同一测试里二次 pumpWidget：不带 key 会复用旧容器
      key: UniqueKey(),
      overrides: [
        appStateProvider.overrideWith(
          () => FakeApp(
            AgentsState(
              workspaces: workspaces,
              conversations: conversations,
              catalog: catalog,
              home: '/Users/me',
              pendingRequests: pendingRequests,
            ),
          ),
        ),
        dshStateProvider.overrideWith(() => FakeDsh(dshSessions)),
        conversationProvider.overrideWith2(LiveController.new),
        devicesProvider.overrideWith(() => FakeDevices(devices)),
      ],
      child: MaterialApp(
        home: Scaffold(
          body: SizedBox(
            // 固定给展开态的宽：收起 / 展开都只是这一列里的事，外层不跟着变
            width: agentsSidebarWidth(false),
            height: 600,
            child: AgentsSidebar(onAddBot: onAddBot ?? (_) {}, onCreateConversation: onCreateConversation ?? (_) {}),
          ),
        ),
      ),
    ),
  );
  final container = ProviderScope.containerOf(tester.element(find.byType(AgentsSidebar)));
  await container.read(appStateProvider.future);
  await container.read(dshStateProvider.future);
  final selection = container.read(sessionSelectionProvider.notifier);
  if (selectedConversationId != null) {
    selection.selectConversation(selectedConversationId, workspaceId: selectedWorkspaceId);
  } else if (selectedSessionId != null) {
    selection.selectSession(selectedSessionId, workspaceId: selectedWorkspaceId);
  } else if (selectedWorkspaceId != null) {
    selection.selectWorkspace(selectedWorkspaceId);
  }
  await tester.pump();
  return container;
}

Finder inBots(String text) => find.descendant(of: find.byType(BotRow), matching: find.text(text));
Finder inConversations(String text) =>
    find.descendant(of: find.byType(ConversationListColumn), matching: find.text(text));
