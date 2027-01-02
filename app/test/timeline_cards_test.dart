// 时间线卡片一律渲染在无界高度的列表项里：任何拿到无限高的卡片都会把列表滚动范围变成无穷，
// 自动滚底随即跳到 infinity，整条时间线空白且再也滚不回来（回归：待审批卡曾用 stretch Row）。
import 'package:fleet/state/timeline.dart';
import 'package:fleet/state/turn_groups.dart';
import 'package:fleet/ui/agents/cards.dart';
import 'package:fleet/ui/agents/list_groups.dart';
import 'package:fleet/ui/agents/request_cards.dart';
import 'package:fleet/ui/agents/retry_row.dart';
import 'package:fleet/ui/agents/turn_rows.dart';
import 'package:fleet/ui/agents/turn_summary_card.dart';
import 'package:fleet/ui/common/copy_button.dart';
import 'package:fleet/ui/common/widgets.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

const _conversationId = 'c1';

const _approval = {
  'type': 'item-start',
  'itemId': 'p1',
  'kind': 'approval',
  'requestId': 'req-1',
  'title': 'Bash',
  'detail': 'Show unmerged branches',
  'input': 'git branch --no-merged develop',
  'options': [
    {'id': 'allow', 'label': '允许'},
    {'id': 'deny', 'label': '拒绝'},
  ],
  'status': 'pending',
};

const _question = {
  'type': 'item-start',
  'itemId': 'q1',
  'kind': 'question',
  'requestId': 'req-2',
  'title': 'Agent 提问',
  'status': 'pending',
  'questions': [
    {
      'id': 'scope',
      'header': '范围',
      'question': '只看本机分支？',
      'options': [
        {'label': '是'},
        {'label': '否'},
      ],
    },
  ],
};

// 覆盖时间线能出现的每种条目
List<Map<String, dynamic>> _allKinds() => [
  {'type': 'user-message', 'text': '梳理一下当前项目的分支情况'},
  {'type': 'turn-start'},
  {'type': 'item-start', 'itemId': 'a1', 'kind': 'assistant', 'text': '# 标题\n\n```dart\nvoid main() {}\n```'},
  {'type': 'item-start', 'itemId': 'r1', 'kind': 'reasoning', 'text': '先看分支'},
  {
    'type': 'item-start',
    'itemId': 't1',
    'kind': 'tool',
    'toolName': 'Bash',
    'title': 'git branch -a',
    'input': 'git branch -a',
    'output': 'main\ndevelop',
  },
  {
    'type': 'item-start',
    'itemId': 't2',
    'kind': 'tool',
    'toolName': 'Edit',
    'diff': {'path': 'a.ts', 'oldText': 'a\nb', 'newText': 'a\nc'},
  },
  {
    'type': 'item-start',
    'itemId': 't3',
    'kind': 'tool',
    'toolName': 'TodoWrite',
    'input': '{"todos":[{"content":"查分支","status":"completed"},{"content":"写报告","status":"in_progress"}]}',
  },
  _approval,
  {
    'type': 'item-start',
    'itemId': 'p2',
    'kind': 'approval',
    'requestId': 'req-3',
    'title': 'Bash',
    'status': 'pending',
    'options': [
      {'id': 'allow', 'label': '允许'},
    ],
  },
  {
    'type': 'item-final',
    'itemId': 'p2',
    'patch': {
      'status': 'resolved',
      'decision': {'optionId': 'allow', 'label': '允许'},
    },
  },
  _question,
  {'type': 'item-start', 'itemId': 'n1', 'kind': 'notice', 'text': '提示'},
  {'type': 'item-start', 'itemId': 'e1', 'kind': 'error', 'text': '出错了', 'status': 'failed'},
  {'type': 'item-start', 'itemId': 'u1', 'kind': 'mystery', 'text': 'x'},
  {'type': 'turn-end', 'status': 'ok'},
];

Widget _list(List<Widget> rows, ScrollController controller) => MaterialApp(
  home: Scaffold(
    body: ListView(
      controller: controller,
      padding: const EdgeInsets.symmetric(vertical: 8),
      children: [for (final row in rows) ReadingRow(row)],
    ),
  ),
);

List<Widget> _cards(Timeline timeline) => [
  for (final entry in timeline.entries)
    TimelineCard(entry, conversationId: _conversationId, onRespond: (_, _) {}, conversationRunning: true),
];

void main() {
  testWidgets('IM 来源的用户气泡标出「来自飞书」；IM 应答的审批显示应答出处', (tester) async {
    final controller = ScrollController();
    addTearDown(controller.dispose);
    final timeline = replayEvents([
      {
        'type': 'user-message',
        'text': '修一下登录页',
        'origin': 'im',
        'originDetail': {
          'channel': 'feishu',
          'senderId': 'ou_1',
          'senderName': '张三',
          'chatId': 'oc_1',
          'messageId': 'om_1',
        },
      },
      {'type': 'user-message', 'text': 'web 消息'},
      {'type': 'turn-start'},
      _approval,
      {
        'type': 'item-final',
        'itemId': 'p1',
        'patch': {
          'status': 'resolved',
          'decision': {'optionId': 'allow', 'label': '允许'},
        },
      },
      {
        'type': 'item-update',
        'itemId': 'p1',
        'patch': {
          'resolvedBy': {'channel': 'feishu', 'senderId': 'ou_1', 'senderName': '张三'},
        },
      },
    ], turnLive: false);
    await tester.pumpWidget(_list(_cards(timeline), controller));
    await tester.pump();
    expect(find.text('来自飞书'), findsOneWidget);
    expect(find.text('允许 · 由 张三 在飞书里应答'), findsOneWidget);
  });

  testWidgets('每种条目放进列表：滚动范围有限', (tester) async {
    final controller = ScrollController();
    addTearDown(controller.dispose);
    await tester.pumpWidget(_list(_cards(replayEvents(_allKinds(), turnLive: true)), controller));
    await tester.pump();
    expect(controller.position.maxScrollExtent.isFinite, isTrue);
  });

  testWidgets('重试行放进列表可点：滚动范围有限', (tester) async {
    final controller = ScrollController();
    addTearDown(controller.dispose);
    var retries = 0;
    await tester.pumpWidget(_list([RetryRow(onRetry: () => retries += 1)], controller));
    await tester.pump();
    expect(controller.position.maxScrollExtent.isFinite, isTrue);
    await tester.tap(find.text('重试'));
    expect(retries, 1);
  });

  testWidgets('待审批卡与待提问卡在列表里渲染出来并可点', (tester) async {
    final controller = ScrollController();
    addTearDown(controller.dispose);
    final timeline = replayEvents([
      {'type': 'user-message', 'text': '梳理一下分支'},
      {'type': 'turn-start'},
      _approval,
      _question,
    ], turnLive: true);
    await tester.pumpWidget(_list(_cards(timeline), controller));
    await tester.pump();
    expect(controller.position.maxScrollExtent.isFinite, isTrue);
    expect(find.widgetWithText(FilledButton, '允许'), findsOneWidget);
    expect(find.widgetWithText(FilledButton, '提交回答'), findsOneWidget);
    final pending = find.ancestor(of: find.text('Show unmerged branches'), matching: find.byType(ApprovalCard));
    expect(tester.getSize(pending).height, greaterThan(0));
  });

  testWidgets('展开的回合摘要里含待审批卡：滚动范围仍有限', (tester) async {
    final controller = ScrollController();
    addTearDown(controller.dispose);
    final item = TimelineItem(itemId: 'p1', kind: ItemKind.approval, status: ItemStatus.pending)
      ..requestId = 'req-1'
      ..title = 'Bash'
      ..detail = 'Show unmerged branches'
      ..options = [
        {'id': 'allow', 'label': '允许'},
      ];
    final group = TurnGroup(
      user: null,
      visible: const [],
      process: [ItemEntry(item)],
      finished: true,
      end: const TurnEndEntry(TurnStatus.ok),
    );
    await tester.pumpWidget(
      _list([
        TurnSummaryCard(group, conversationId: _conversationId, onRespond: (_, _) {}, conversationRunning: false),
      ], controller),
    );
    await tester.pump();
    expect(controller.position.maxScrollExtent.isFinite, isTrue);
    await tester.tap(find.byType(InkWell));
    await tester.pump();
    expect(controller.position.maxScrollExtent.isFinite, isTrue);
    expect(find.widgetWithText(FilledButton, '允许'), findsOneWidget);
  });

  testWidgets('操作行只挂回合最后一条助手回复：复制 + 收尾时间戳，中间回复不挂', (tester) async {
    final controller = ScrollController();
    addTearDown(controller.dispose);
    final endedAt = DateTime.now().subtract(const Duration(minutes: 5));
    final timeline = replayRecords([
      {
        'at': '2026-12-23T12:00:00.000Z',
        'event': {'type': 'user-message', 'text': '你好'},
      },
      {
        'at': '2026-12-23T12:00:01.000Z',
        'event': {'type': 'turn-start'},
      },
      {
        'at': '2026-12-23T12:00:02.000Z',
        'event': {'type': 'item-start', 'itemId': 'a1', 'kind': 'assistant', 'text': '第一条'},
      },
      {
        'at': '2026-12-23T12:00:03.000Z',
        'event': {
          'type': 'item-final',
          'itemId': 'a1',
          'patch': {'text': '第一条'},
        },
      },
      {
        'at': '2026-12-23T12:00:04.000Z',
        'event': {'type': 'item-start', 'itemId': 'a2', 'kind': 'assistant', 'text': '最后一条'},
      },
      {
        'at': '2026-12-23T12:00:05.000Z',
        'event': {
          'type': 'item-final',
          'itemId': 'a2',
          'patch': {'text': '最后一条'},
        },
      },
      {
        'at': endedAt.toUtc().toIso8601String(),
        'event': {
          'type': 'turn-end',
          'status': 'ok',
          'usage': {'durationMs': 5000, 'inputTokens': 10, 'outputTokens': 5},
        },
      },
    ], turnLive: false);
    final groups = groupTurns(timeline.entries, conversationRunning: false);
    expect(groups, hasLength(1));
    final rows = buildTurnRows(
      groups,
      conversationId: _conversationId,
      running: false,
      onRespond: (_, _) {},
      onRetry: (_) {},
    );
    await tester.pumpWidget(_list(rows, controller));
    await tester.pump();
    expect(controller.position.maxScrollExtent.isFinite, isTrue);
    final copy = find.byTooltip('复制回复');
    expect(copy, findsOneWidget);
    expect(tester.widget<CopyButton>(find.ancestor(of: copy, matching: find.byType(CopyButton))).text, '最后一条');
    expect(find.text(formatMessageTime(endedAt)), findsOneWidget);
  });

  testWidgets('运行中回合不显示复制/时间操作行', (tester) async {
    final controller = ScrollController();
    addTearDown(controller.dispose);
    final timeline = replayEvents([
      {'type': 'user-message', 'text': '在跑'},
      {'type': 'turn-start'},
      {'type': 'item-start', 'itemId': 'a1', 'kind': 'assistant', 'text': '流式中'},
      {'type': 'item-delta', 'itemId': 'a1', 'field': 'text', 'delta': '…'},
    ], turnLive: true);
    final groups = groupTurns(timeline.entries, conversationRunning: true);
    final rows = buildTurnRows(
      groups,
      conversationId: _conversationId,
      running: true,
      onRespond: (_, _) {},
      onRetry: (_) {},
    );
    await tester.pumpWidget(_list(rows, controller));
    await tester.pump();
    expect(controller.position.maxScrollExtent.isFinite, isTrue);
    expect(find.byTooltip('复制回复'), findsNothing);
  });

  testWidgets('用户气泡：复制按钮 hover 才显形，占位常驻不引起布局跳动', (tester) async {
    final controller = ScrollController();
    addTearDown(controller.dispose);
    final timeline = replayEvents([
      {'type': 'user-message', 'text': '梳理一下分支'},
    ], turnLive: false);
    await tester.pumpWidget(_list(_cards(timeline), controller));
    await tester.pump();

    final opacity = find.ancestor(of: find.byType(CopyButton), matching: find.byType(AnimatedOpacity));
    expect(opacity, findsOneWidget);
    expect(tester.widget<AnimatedOpacity>(opacity).opacity, 0);
    final bubble = find.byType(SelectableText);
    final before = tester.getTopLeft(bubble);

    final gesture = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await gesture.addPointer(location: tester.getCenter(bubble));
    await tester.pumpAndSettle();
    expect(tester.widget<AnimatedOpacity>(opacity).opacity, 1);
    expect(tester.getTopLeft(bubble), before);

    await gesture.removePointer();
    await tester.pumpAndSettle();
    expect(tester.widget<AnimatedOpacity>(opacity).opacity, 0);
  });
}
