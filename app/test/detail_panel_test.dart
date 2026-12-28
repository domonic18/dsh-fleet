import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:fleet/client/dto.dart';
import 'package:fleet/state/detail_data.dart';
import 'package:fleet/state/detail_panel.dart';
import 'package:fleet/state/timeline.dart';
import 'package:fleet/ui/agents/conversation_header.dart';
import 'package:fleet/ui/agents/detail_panel.dart';
import 'package:fleet/ui/agents/diff_card.dart';

const _conversation = ConversationRecord(
  id: 'c1',
  workspaceId: 'w1',
  agentId: 'claude-code',
  kind: 'claude-code',
  title: '修一个 bug',
  createdAt: '2026-12-28T01:00:00.000Z',
  updatedAt: '2026-12-28T02:00:00.000Z',
  status: 'idle',
  resolvedModel: 'claude-opus-4-7',
);

const _agent = CatalogItem(
  id: 'claude-code',
  kind: 'claude-code',
  label: 'Claude Code',
  available: true,
  permissionModes: ['default', 'plan'],
  defaultModel: 'sonnet',
  defaultPermissionMode: 'plan',
);

List<TimelineEntry> _entries({bool withExtra = true, bool withUsage = true}) => projectEvents([
  {'type': 'user-message', 'text': '改一下'},
  {'type': 'turn-start'},
  {
    'type': 'item-start',
    'itemId': 't1',
    'kind': 'tool',
    'toolName': 'Edit',
    'title': 'Edit',
    'diff': {'path': 'lib/a.ts', 'oldText': 'a', 'newText': 'b'},
  },
  {'type': 'item-final', 'itemId': 't1', 'patch': {'status': 'done'}},
  if (withExtra) ...[
    {
      'type': 'item-start',
      'itemId': 'td',
      'kind': 'tool',
      'toolName': 'TodoWrite',
      'input': '{"todos":[{"content":"读代码","status":"completed"},{"content":"改测试","status":"in_progress"}]}',
    },
    {'type': 'item-final', 'itemId': 'td', 'patch': {'status': 'done'}},
    {'type': 'item-start', 'itemId': 'ap', 'kind': 'approval', 'title': '审批'},
    {'type': 'item-final', 'itemId': 'ap', 'patch': {'status': 'resolved'}},
    {'type': 'item-start', 'itemId': 'q1', 'kind': 'question'},
    {'type': 'item-final', 'itemId': 'q1', 'patch': {'status': 'answered'}},
  ],
  {'type': 'item-start', 'itemId': 'a1', 'kind': 'assistant'},
  {'type': 'item-final', 'itemId': 'a1', 'patch': {'text': '好了'}},
  {
    'type': 'turn-end',
    'status': 'ok',
    if (withUsage) 'usage': {'durationMs': 12000, 'inputTokens': 100, 'outputTokens': 50, 'costUsd': 0.05},
  },
]).entries;

Future<void> _pumpPanel(
  WidgetTester tester, {
  String initialTab = detailTabInfo,
  List<TimelineEntry>? entries,
  VoidCallback? onClose,
  VoidCallback? onRename,
  bool conversationRunning = false,
  void Function(Rect anchor)? onPickModel,
  void Function(Rect anchor)? onPickMode,
  void Function(Rect anchor)? onOpenAgentSettings,
}) async {
  var tab = initialTab;
  await tester.pumpWidget(
    MaterialApp(
      home: Scaffold(
        body: Align(
          alignment: Alignment.topLeft,
          child: SizedBox(
            width: 300,
            height: 580,
            child: StatefulBuilder(
              builder: (context, setState) => DetailPanelBody(
                conversation: _conversation,
                agent: _agent,
                workspaceName: 'demo',
                entries: entries ?? _entries(),
                conversationRunning: conversationRunning,
                tab: tab,
                onTab: (next) => setState(() => tab = next),
                onClose: onClose ?? () {},
                onRename: onRename ?? () {},
                onPickModel: onPickModel ?? (_) {},
                onPickMode: onPickMode ?? (_) {},
                onOpenAgentSettings: onOpenAgentSettings ?? (_) {},
              ),
            ),
          ),
        ),
      ),
    ),
  );
}

void main() {
  test('DetailData 聚合改动、最新 Todo、计数与用量合计', () {
    final data = DetailData.from(_entries(), conversationRunning: false);
    expect(data.diffs.map((diff) => diff.path), ['lib/a.ts']);
    expect(data.latestTodo?.map((todo) => todo.content), ['读代码', '改测试']);
    expect(data.turns, 1);
    expect(data.tools, 2);
    expect(data.approvals, 1);
    expect(data.questions, 1);
    expect(data.hasUsage, isTrue);
    expect(data.totalUsage?.totalTokens, 150);
    expect(data.totalUsage?.durationMs, 12000);
    expect(data.totalUsage?.costUsd, closeTo(0.05, 1e-9));
    expect(data.totalSteps, 2);
  });

  test('DetailData 累加多回合用量，无 usage 时为空', () {
    final entries = [
      ..._entries(),
      ...projectEvents([
        {'type': 'user-message', 'text': '再来'},
        {'type': 'turn-start'},
        {'type': 'item-start', 'itemId': 't2', 'kind': 'tool', 'toolName': 'Bash'},
        {'type': 'item-final', 'itemId': 't2', 'patch': {'status': 'done'}},
        {'type': 'turn-end', 'status': 'ok', 'usage': {'durationMs': 3000, 'inputTokens': 1000, 'outputTokens': 500}},
      ]).entries,
    ];
    final data = DetailData.from(entries, conversationRunning: false);
    expect(data.turns, 2);
    expect(data.tools, 3);
    expect(data.totalUsage?.durationMs, 15000);
    expect(data.totalUsage?.totalTokens, 1650);
    expect(data.totalUsage?.costUsd, closeTo(0.05, 1e-9));

    final bare = DetailData.from(_entries(withExtra: false, withUsage: false), conversationRunning: false);
    expect(bare.hasUsage, isFalse);
    expect(bare.totalUsage, isNull);
  });

  test('detailPanelProvider 开关与 tab 选择', () {
    final container = ProviderContainer();
    addTearDown(container.dispose);
    expect(container.read(detailPanelProvider).open, isFalse);
    container.read(detailPanelProvider.notifier).toggle();
    expect(container.read(detailPanelProvider).open, isTrue);
    container.read(detailPanelProvider.notifier).selectTab(detailTabUsage);
    expect(container.read(detailPanelProvider).tab, detailTabUsage);
    container.read(detailPanelProvider.notifier).close();
    expect(container.read(detailPanelProvider).open, isFalse);
    expect(container.read(detailPanelProvider).tab, detailTabUsage);
  });

  group('DetailPanelBody', () {
    testWidgets('信息 tab：标题、统计卡、可点行与次要信息', (tester) async {
      await _pumpPanel(tester);
      expect(find.text('对话详情'), findsOneWidget);
      expect(find.text('Claude Code'), findsOneWidget);
      expect(find.text('修一个 bug'), findsOneWidget);
      expect(find.text('共 1 轮'), findsOneWidget);
      // 统计卡：时长 / 步骤 / 改动文件 / tokens 每秒
      expect(find.text('12 秒'), findsOneWidget);
      expect(find.text('时长'), findsOneWidget);
      expect(find.text('步骤'), findsOneWidget);
      expect(find.text('改动文件'), findsOneWidget);
      expect(find.text('tokens/秒'), findsOneWidget);
      expect(find.text('4.2'), findsOneWidget);
      expect(find.text('已用 150 tokens · 费用 \$0.05'), findsOneWidget);
      // 可点行
      expect(find.text('工作区'), findsOneWidget);
      expect(find.text('demo'), findsOneWidget);
      expect(find.text('模型'), findsOneWidget);
      expect(find.text('claude-opus-4-7'), findsOneWidget);
      expect(find.text('权限模式'), findsOneWidget);
      expect(find.text('plan'), findsOneWidget);
      expect(find.text('Agent 设置'), findsOneWidget);
      // 次要信息
      expect(find.text('空闲'), findsOneWidget);
      expect(find.text('回合 1 · 工具 2 · 审批 1 · 提问 1'), findsOneWidget);
      expect(find.text('信息'), findsOneWidget);
      expect(find.text('改动 1'), findsOneWidget);
      expect(find.text('用量'), findsOneWidget);
      expect(find.text('进度'), findsOneWidget);
    });

    testWidgets('行点击回传锚点矩形；运行中行不可点', (tester) async {
      Rect? modelAnchor;
      var agentSettings = 0;
      await _pumpPanel(
        tester,
        onPickModel: (anchor) => modelAnchor = anchor,
        onOpenAgentSettings: (_) => agentSettings++,
      );
      await tester.tap(find.text('模型'));
      await tester.pump();
      expect(modelAnchor, isNotNull);
      expect(modelAnchor!.width, greaterThan(0));
      await tester.tap(find.text('Agent 设置'));
      await tester.pump();
      expect(agentSettings, 1);

      Rect? runningAnchor;
      await _pumpPanel(tester, conversationRunning: true, onPickModel: (anchor) => runningAnchor = anchor);
      await tester.tap(find.text('模型'));
      await tester.pump();
      expect(runningAnchor, isNull);
      expect(find.text('模型'), findsOneWidget);
    });

    testWidgets('无回调时隐藏模型/权限模式/Agent 设置行', (tester) async {
      var tab = detailTabInfo;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SizedBox(
              width: 300,
              height: 580,
              child: StatefulBuilder(
                builder: (context, setState) => DetailPanelBody(
                  conversation: _conversation,
                  agent: _agent,
                  workspaceName: 'demo',
                  entries: _entries(),
                  conversationRunning: false,
                  tab: tab,
                  onTab: (next) => setState(() => tab = next),
                  onClose: () {},
                  onRename: () {},
                ),
              ),
            ),
          ),
        ),
      );
      expect(find.text('工作区'), findsOneWidget);
      expect(find.text('模型'), findsNothing);
      expect(find.text('权限模式'), findsNothing);
      expect(find.text('Agent 设置'), findsNothing);
    });

    testWidgets('关闭与重命名按钮回调', (tester) async {
      var closed = false;
      var renamed = false;
      await _pumpPanel(tester, onClose: () => closed = true, onRename: () => renamed = true);
      await tester.tap(find.byTooltip('关闭详情面板'));
      await tester.tap(find.byTooltip('重命名对话'));
      expect(closed, isTrue);
      expect(renamed, isTrue);
    });

    testWidgets('改动 tab：列出 path +n −m，点击弹窗展开 DiffCard', (tester) async {
      await _pumpPanel(tester);
      await tester.tap(find.text('改动 1'));
      await tester.pumpAndSettle();
      expect(find.text('lib/a.ts'), findsOneWidget);
      expect(find.text('+1'), findsOneWidget);
      expect(find.text('−1'), findsOneWidget);

      await tester.tap(find.text('lib/a.ts'));
      await tester.pumpAndSettle();
      expect(find.byType(DiffCard), findsOneWidget);
      expect(find.text('-a'), findsOneWidget);
      expect(find.text('+b'), findsOneWidget);

      await tester.tap(find.text('关闭'));
      await tester.pumpAndSettle();
      expect(find.byType(DiffCard), findsNothing);
    });

    testWidgets('用量 tab：逐回合行与合计', (tester) async {
      final entries = [
        ..._entries(),
        ...projectEvents([
          {'type': 'user-message', 'text': '再来'},
          {'type': 'turn-start'},
          {'type': 'item-start', 'itemId': 't2', 'kind': 'tool', 'toolName': 'Bash'},
          {'type': 'item-final', 'itemId': 't2', 'patch': {'status': 'done'}},
          {'type': 'turn-end', 'status': 'ok', 'usage': {'durationMs': 3000, 'inputTokens': 1000, 'outputTokens': 500}},
        ]).entries,
      ];
      await _pumpPanel(tester, entries: entries);
      await tester.tap(find.text('用量'));
      await tester.pumpAndSettle();
      expect(find.text('第 1 回合'), findsOneWidget);
      expect(find.text('12 秒 · 2 步 · 150 tokens'), findsOneWidget);
      expect(find.text('第 2 回合'), findsOneWidget);
      expect(find.text('3 秒 · 1 步 · 1.5k tokens'), findsOneWidget);
      expect(find.text('合计'), findsOneWidget);
      expect(find.text('15 秒 · 3 步 · 1.6k tokens'), findsOneWidget);
    });

    testWidgets('进度 tab：显示最新 Todo 进度卡', (tester) async {
      await _pumpPanel(tester);
      await tester.tap(find.text('进度'));
      await tester.pumpAndSettle();
      expect(find.text('任务进度'), findsOneWidget);
      expect(find.text('1/2'), findsOneWidget);
      expect(find.text('读代码'), findsOneWidget);
      expect(find.text('改测试'), findsOneWidget);
    });

    testWidgets('无 usage / 无 Todo 时隐藏 chip，非法 tab 回落信息', (tester) async {
      await _pumpPanel(tester, entries: _entries(withExtra: false, withUsage: false), initialTab: detailTabUsage);
      expect(find.text('用量'), findsNothing);
      expect(find.text('进度'), findsNothing);
      expect(find.text('工作区'), findsOneWidget);
      // 无 usage：时长与速率显示「—」，不渲染已用 tokens 行
      expect(find.text('—'), findsNWidgets(2));
      expect(find.textContaining('已用'), findsNothing);
    });
  });

  testWidgets('ConversationHeader 的详情面板按钮回调切换', (tester) async {
    var toggled = false;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ConversationHeader(
            conversation: _conversation,
            agent: _agent,
            panelOpen: false,
            onRename: () {},
            onDetail: () {},
            onDelete: () {},
            onTogglePanel: () => toggled = true,
          ),
        ),
      ),
    );
    expect(find.byIcon(Icons.view_sidebar_outlined), findsOneWidget);
    await tester.tap(find.byTooltip('对话详情面板'));
    expect(toggled, isTrue);
  });
}
