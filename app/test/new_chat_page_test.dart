import 'package:fleet/client/dto.dart';
import 'package:fleet/client/prefs.dart';
import 'package:fleet/client/dto_devices.dart';
import 'package:fleet/client/sse.dart';
import 'package:fleet/state/app_state.dart';
import 'package:fleet/state/conversation.dart';
import 'package:fleet/state/devices_state.dart';
import 'package:fleet/state/dsh_state.dart';
import 'package:fleet/state/session_selection.dart';
import 'package:fleet/state/timeline.dart';
import 'package:fleet/ui/agents/new_chat_page.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

const _localBot = WorkspaceRecord(id: 'w1', path: '/Users/me/alpha', name: 'alpha', addedAt: '2026-12-01T00:00:00.000Z');
const _remoteBot = WorkspaceRecord(id: 'w2', path: '/srv/gamma', name: 'gamma', addedAt: '2026-12-02T00:00:00.000Z', deviceId: 'dev1', deviceName: 'GPU 盒子');

const _created = ConversationRecord(
  id: 'c1',
  workspaceId: 'w1',
  agentId: 'claude-code',
  kind: 'claude-code',
  title: '新对话',
  createdAt: '2026-12-31T00:00:00.000Z',
  updatedAt: '2026-12-31T00:00:00.000Z',
  status: ConversationStatus.idle,
);

class _FakeApp extends AppStateController {
  final created = <String>[];

  @override
  Future<AgentsState> build() async => const AgentsState(
    workspaces: [_localBot, _remoteBot],
    conversations: [],
    catalog: [CatalogItem(id: 'claude-code', kind: 'claude-code', label: 'Claude Code', available: true, permissionModes: [], efforts: [])],
    home: '/Users/me',
  );

  @override
  Future<ConversationRecord> createConversation({required String workspaceId, required String agentId, String? model, String? permissionMode, String? effort}) async {
    created.add('$workspaceId/$agentId');
    return _created;
  }
}

class _FakeDevices extends DevicesController {
  static final reconnected = <String>[];

  @override
  DevicesState build() => const DevicesState(devices: [
    DeviceView(id: 'dev1', name: 'GPU 盒子', sshHost: 'gpu-box', remoteDir: '/srv', addedAt: '2026-12-01T00:00:00.000Z', status: DeviceStatus.online),
    DeviceView(id: 'dev2', name: '旧机器', sshHost: 'old-box', remoteDir: '/srv', addedAt: '2026-12-02T00:00:00.000Z', status: DeviceStatus.offline),
  ], loaded: true);

  @override
  Future<void> reconnect(String id) async {
    reconnected.add(id);
  }
}

class _FakeDsh extends DshStateController {
  @override
  Future<DshState> build() async => const DshState(engine: 'ready', sessions: [], source: 'engine');
}

class _FakeConversation extends ConversationController {
  _FakeConversation(super.conversationId);

  static final prompts = <String>[];

  @override
  ConversationState? build() => ConversationState(conversation: null, timeline: Timeline(), sseStatus: SseStatus.online);

  @override
  Future<void> prompt(String text, {List<String> attachmentIds = const []}) async {
    prompts.add(text);
  }
}

Future<_FakeApp> _pump(WidgetTester tester, {String? initialWorkspaceId}) async {
  tester.view.physicalSize = const Size(1400, 1000);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);
  writePref('fleet.selection', '');
  final app = _FakeApp();
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        appStateProvider.overrideWith(() => app),
        devicesProvider.overrideWith(() => _FakeDevices()),
        dshStateProvider.overrideWith(() => _FakeDsh()),
        conversationProvider.overrideWith2(_FakeConversation.new),
      ],
      child: MaterialApp(
        home: Builder(
          builder: (context) => Scaffold(
            body: TextButton(onPressed: () => NewChatPage.open(context, initialWorkspaceId: initialWorkspaceId), child: const Text('open')),
          ),
        ),
      ),
    ),
  );
  await tester.tap(find.text('open'));
  await tester.pumpAndSettle();
  return app;
}

void main() {
  setUp(() {
    _FakeDevices.reconnected.clear();
    _FakeConversation.prompts.clear();
  });

  testWidgets('主机选择器：切到远程设备过滤机器人；选离线设备触发重连', (tester) async {
    await _pump(tester, initialWorkspaceId: 'w1');
    expect(find.text('今天要做什么？'), findsOneWidget);
    expect(find.text('alpha'), findsOneWidget);

    await tester.tap(find.text('这台电脑'));
    await tester.pumpAndSettle();
    expect(find.text('GPU 盒子'), findsOneWidget);
    expect(find.text('旧机器'), findsOneWidget);
    expect(find.text('＋ 添加主机'), findsOneWidget);
    expect(find.text('⚙ 管理主机'), findsOneWidget);

    await tester.tap(find.text('GPU 盒子'));
    await tester.pumpAndSettle();
    expect(find.text('gamma'), findsOneWidget);
    expect(find.textContaining('对话在「GPU 盒子」上创建'), findsOneWidget);

    await tester.tap(find.text('GPU 盒子').first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('旧机器'));
    await tester.pumpAndSettle();
    expect(_FakeDevices.reconnected, ['dev2']);
    // 旧机器下没有机器人：发送钮禁用
    expect(tester.widget<IconButton>(find.ancestor(of: find.byTooltip('创建对话'), matching: find.byType(IconButton))).onPressed, isNull);
  });

  testWidgets('创建并发送首条任务：createConversation + prompt + 选中新对话并返回', (tester) async {
    final app = await _pump(tester, initialWorkspaceId: 'w1');
    await tester.enterText(find.byType(TextField), '修一个 bug');
    await tester.tap(find.byTooltip('创建对话'));
    await tester.pumpAndSettle();
    expect(app.created, ['w1/claude-code']);
    expect(_FakeConversation.prompts, ['修一个 bug']);
    final container = ProviderScope.containerOf(tester.element(find.text('open')));
    expect(container.read(sessionSelectionProvider), const ConversationSelection('w1', 'c1'));
    expect(find.text('今天要做什么？'), findsNothing);
  });

  testWidgets('留空只创建不发消息', (tester) async {
    final app = await _pump(tester, initialWorkspaceId: 'w1');
    await tester.tap(find.byTooltip('创建对话'));
    await tester.pumpAndSettle();
    expect(app.created, ['w1/claude-code']);
    expect(_FakeConversation.prompts, isEmpty);
  });

  testWidgets('没有选中机器人时默认落本机首个机器人，发送钮可用', (tester) async {
    final app = await _pump(tester);
    expect(find.text('alpha'), findsOneWidget);
    await tester.tap(find.byTooltip('创建对话'));
    await tester.pumpAndSettle();
    expect(app.created, ['w1/claude-code']);
  });
}
