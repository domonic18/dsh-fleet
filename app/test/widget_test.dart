import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:fleet/client/dto.dart';
import 'package:fleet/client/turn_usage.dart';
import 'package:fleet/ui/agents/attachment_chips.dart';
import 'package:fleet/ui/agents/cards.dart';
import 'package:fleet/ui/agents/detail_dialog.dart';
import 'package:fleet/ui/agents/diff_card.dart';
import 'package:fleet/ui/agents/tool_cards.dart';
import 'package:fleet/ui/agents/turn_summary_card.dart';
import 'package:fleet/state/timeline.dart';
import 'package:fleet/state/turn_groups.dart';

Widget _host(Widget child) => MaterialApp(home: Scaffold(body: child));

void main() {
  group('审批卡', () {
    testWidgets('pending 时点选项回调 optionId', (tester) async {
      String? seenRequestId;
      Map<String, dynamic>? seenDecision;
      final item = TimelineItem(itemId: 'approval-1', kind: ItemKind.approval, status: ItemStatus.pending)
        ..requestId = 'approval-1'
        ..title = '执行命令'
        ..options = [
          {'id': 'allow', 'label': '允许'},
          {'id': 'reject', 'label': '拒绝'},
        ];
      await tester.pumpWidget(_host(TimelineCard(
        ItemEntry(item),
        conversationId: 'c1',
        onRespond: (requestId, decision) {
          seenRequestId = requestId;
          seenDecision = decision;
        },
        conversationRunning: true,
      )));

      await tester.tap(find.text('允许'));
      expect(seenRequestId, 'approval-1');
      expect(seenDecision, {'optionId': 'allow'});
    });

    testWidgets('resolved 后不渲染操作按钮，显示决定标签', (tester) async {
      final item = TimelineItem(itemId: 'approval-1', kind: ItemKind.approval, status: ItemStatus.resolved)
        ..requestId = 'approval-1'
        ..title = '执行命令'
        ..decision = {'optionId': 'allow', 'label': '已允许'};
      await tester.pumpWidget(_host(TimelineCard(
        ItemEntry(item),
        conversationId: 'c1',
        onRespond: (_, _) => fail('resolved 后不应回调'),
        conversationRunning: false,
      )));

      expect(find.text('已允许'), findsOneWidget);
      expect(find.byType(FilledButton), findsNothing);
    });
  });

  group('提问卡', () {
    testWidgets('全部回答后才可提交，载荷带 answers 映射', (tester) async {
      String? seenRequestId;
      Map<String, dynamic>? seenDecision;
      final item = TimelineItem(itemId: 'question-1', kind: ItemKind.question, status: ItemStatus.pending)
        ..requestId = 'question-1'
        ..questions = [
          {'id': 'q1', 'question': '改哪个文件？'},
          {'id': 'q2', 'question': '提交信息写什么？'},
        ];
      await tester.pumpWidget(_host(TimelineCard(
        ItemEntry(item),
        conversationId: 'c1',
        onRespond: (requestId, decision) {
          seenRequestId = requestId;
          seenDecision = decision;
        },
        conversationRunning: true,
      )));

      FilledButton submitButton() => tester.widget<FilledButton>(
        find.ancestor(of: find.text('提交回答'), matching: find.byType(FilledButton)),
      );
      expect(submitButton().onPressed, isNull);

      await tester.enterText(find.byType(TextField).at(0), 'a.dart');
      await tester.pump();
      expect(submitButton().onPressed, isNull);

      await tester.enterText(find.byType(TextField).at(1), 'fix: 修复空指针');
      await tester.pump();
      expect(submitButton().onPressed, isNotNull);

      await tester.tap(find.text('提交回答'));
      expect(seenRequestId, 'question-1');
      expect(seenDecision, {
        'answers': {'q1': 'a.dart', 'q2': 'fix: 修复空指针'},
      });
    });
  });

  group('diff 卡', () {
    testWidgets('折叠态显示路径与增删计数，展开显示红绿行', (tester) async {
      const diff = DiffInfo(path: 'lib/a.ts', oldText: 'a\nb\nc', newText: 'a\nB\nc');
      await tester.pumpWidget(_host(const DiffCard(diff)));
      expect(find.text('lib/a.ts'), findsOneWidget);
      expect(find.text('+1'), findsOneWidget);
      expect(find.text('−1'), findsOneWidget);
      expect(find.text('-b'), findsNothing);

      await tester.tap(find.text('lib/a.ts'));
      await tester.pumpAndSettle();
      expect(find.text('-b'), findsOneWidget);
      expect(find.text('+B'), findsOneWidget);
    });

    testWidgets('工具卡带 diff 时以 diff 卡替代输入原文', (tester) async {
      final item = TimelineItem(itemId: 't1', kind: ItemKind.tool, status: ItemStatus.done)
        ..toolName = 'Edit'
        ..title = 'Edit'
        ..input = '{"file_path":"a.ts"}'
        ..diff = const DiffInfo(path: 'a.ts', oldText: 'a', newText: 'b');
      await tester.pumpWidget(_host(ToolCard(item)));
      // 旧转录里标题就是工具名：不重复显示成「Edit：Edit」
      expect(find.text('Edit：Edit'), findsNothing);
      await tester.tap(find.text('Edit'));
      await tester.pumpAndSettle();
      expect(find.byType(DiffCard), findsOneWidget);
      expect(find.text('输入'), findsNothing);
    });
  });

  group('对话详情', () {
    const conversation = ConversationRecord(
      id: 'c1',
      workspaceId: 'w1',
      agentId: 'claude-code',
      kind: 'claude-code',
      title: '修一个 bug',
      createdAt: '2026-12-28T01:00:00.000Z',
      updatedAt: '2026-12-28T02:00:00.000Z',
      status: ConversationStatus.idle,
      resolvedModel: 'claude-opus-4-7',
    );
    const agent = CatalogItem(
      id: 'claude-code',
      kind: 'claude-code',
      label: 'Claude Code',
      available: true,
      permissionModes: [],
      defaultModel: 'sonnet',
      defaultPermissionMode: 'plan',
    );
    final snapshot = <String, dynamic>{
      'conversation': {'id': 'c1'},
      'events': [
        {'seq': 1, 'at': '', 'event': {'type': 'turn-start'}},
        {'seq': 2, 'at': '', 'event': {'type': 'item-start', 'itemId': 't', 'kind': 'tool'}},
        {'seq': 3, 'at': '', 'event': {'type': 'item-start', 'itemId': 'p', 'kind': 'approval'}},
        {'seq': 4, 'at': '', 'event': {'type': 'item-start', 'itemId': 'q', 'kind': 'question'}},
      ],
    };

    Future<void> open(WidgetTester tester, Future<Map<String, dynamic>> Function() load) async {
      await tester.pumpWidget(_host(Builder(
        builder: (context) => TextButton(
          onPressed: () => showConversationDetailDialog(context, conversation: conversation, agent: agent, workspaceName: 'demo', loadSnapshot: load),
          child: const Text('open'),
        ),
      )));
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
    }

    testWidgets('元数据回落 Agent 默认值并显示统计与导出入口', (tester) async {
      await open(tester, () async => snapshot);
      expect(find.text('修一个 bug'), findsOneWidget);
      expect(find.text('Claude Code'), findsOneWidget);
      expect(find.text('claude-code'), findsOneWidget);
      expect(find.text('demo'), findsOneWidget);
      expect(find.text('sonnet'), findsOneWidget);
      expect(find.text('实际 claude-opus-4-7'), findsOneWidget);
      expect(find.text('plan'), findsOneWidget);
      expect(find.text('回合 1 · 工具 1 · 审批 1 · 提问 1'), findsOneWidget);
      expect(find.text('导出 Markdown'), findsOneWidget);
      expect(find.text('导出 JSON'), findsOneWidget);
    });

    testWidgets('快照拉取失败显示错误而非崩溃', (tester) async {
      await open(tester, () async => throw Exception('boom'));
      expect(find.text('快照拉取失败：Exception: boom'), findsOneWidget);
      expect(find.text('导出 Markdown'), findsOneWidget);
    });
  });
  group('附件 chip', () {
    const file = AttachmentMeta(id: 'a1', name: 'notes.txt', kind: 'file', mimeType: 'application/octet-stream', size: 2048);
    const image = AttachmentMeta(id: 'a2', name: 'shot.png', kind: 'image', mimeType: 'image/png', size: 11);

    testWidgets('用户气泡：文件 chip 显示名称与大小，图片 chip 加载失败回落占位图，无移除按钮', (tester) async {
      await tester.pumpWidget(_host(TimelineCard(
        const UserEntry('看看', attachments: [file, image]),
        conversationId: 'c1',
        onRespond: (_, _) => fail('用户气泡不应回调'),
        conversationRunning: false,
      )));
      await tester.pumpAndSettle();
      expect(find.text('看看'), findsOneWidget);
      expect(find.text('notes.txt'), findsOneWidget);
      expect(find.text('2.0 KB'), findsOneWidget);
      expect(find.byIcon(Icons.insert_drive_file_outlined), findsOneWidget);
      expect(find.byIcon(Icons.broken_image_outlined), findsOneWidget);
      expect(find.byIcon(Icons.close), findsNothing);
    });

    testWidgets('待发区 chip 带 onRemove 时点 × 回调该附件', (tester) async {
      AttachmentMeta? removed;
      await tester.pumpWidget(_host(AttachmentChips(const [file], conversationId: 'c1', onRemove: (attachment) => removed = attachment)));
      await tester.tap(find.byIcon(Icons.close));
      expect(removed?.id, 'a1');
    });
  });

  group('Todo 进度卡', () {
    testWidgets('TodoWrite 渲染成进度清单，显示完成计数与逐项状态图标', (tester) async {
      final item = TimelineItem(itemId: 't1', kind: ItemKind.tool, status: ItemStatus.done)
        ..toolName = 'TodoWrite'
        ..input = '{"todos":[{"content":"读代码","status":"completed"},{"content":"改测试","status":"in_progress"},{"content":"跑 lint","status":"pending"}]}';
      await tester.pumpWidget(_host(TimelineCard(
        ItemEntry(item),
        conversationId: 'c1',
        onRespond: (_, _) => fail('Todo 卡不应回调'),
        conversationRunning: false,
      )));
      expect(find.text('任务进度'), findsOneWidget);
      expect(find.text('1/3'), findsOneWidget);
      expect(find.text('读代码'), findsOneWidget);
      expect(find.text('改测试'), findsOneWidget);
      expect(find.text('跑 lint'), findsOneWidget);
      expect(find.byIcon(Icons.check_circle_rounded), findsOneWidget);
      expect(find.byIcon(Icons.radio_button_checked_rounded), findsOneWidget);
      expect(find.byIcon(Icons.radio_button_unchecked_rounded), findsOneWidget);
    });
  });

  group('回合摘要卡', () {
    testWidgets('折叠态只显示计数，展开还原过程条目', (tester) async {
      final entries = projectEvents([
        {'type': 'user-message', 'text': '修一下'},
        {'type': 'item-start', 'itemId': 't1', 'kind': 'tool', 'toolName': 'Bash', 'title': 'ls'},
        {'type': 'item-final', 'itemId': 't1', 'patch': {'status': 'done'}},
        {'type': 'item-start', 'itemId': 'a1', 'kind': 'assistant'},
        {'type': 'item-final', 'itemId': 'a1', 'patch': {'text': '好了'}},
        {'type': 'turn-end', 'status': 'ok'},
      ]).entries;
      final group = groupTurns(entries, conversationRunning: false).single;
      await tester.pumpWidget(_host(TurnSummaryCard(
        group,
        conversationId: 'c1',
        onRespond: (_, _) => fail('折叠条目不应回调'),
        conversationRunning: false,
      )));
      expect(find.text('已完成 · 1 次工具调用 · 1 条消息'), findsOneWidget);
      expect(find.text('Bash：ls'), findsNothing);
      await tester.tap(find.text('已完成 · 1 次工具调用 · 1 条消息'));
      await tester.pumpAndSettle();
      expect(find.text('Bash：ls'), findsOneWidget);
    });
  });

  group('回合统计', () {
    testWidgets('助手脚注右侧显示时长 · 步 · tokens', (tester) async {
      final item = TimelineItem(itemId: 'a1', kind: ItemKind.assistant, status: ItemStatus.done)..text = '好了';
      await tester.pumpWidget(_host(TimelineCard(
        ItemEntry(item),
        conversationId: 'c1',
        onRespond: (_, _) => fail('统计脚注不应回调'),
        conversationRunning: false,
        usage: const TurnUsage(durationMs: 12000, inputTokens: 120, outputTokens: 30),
        toolCount: 2,
      )));
      expect(find.text('12 秒 · 2 步 · 150 tokens'), findsOneWidget);
    });

    testWidgets('回合摘要卡 trailing 显示同款统计', (tester) async {
      final entries = projectEvents([
        {'type': 'user-message', 'text': '跑一下'},
        {'type': 'item-start', 'itemId': 't1', 'kind': 'tool', 'toolName': 'Bash'},
        {'type': 'item-final', 'itemId': 't1', 'patch': {'status': 'done'}},
        {'type': 'item-start', 'itemId': 'a1', 'kind': 'assistant'},
        {'type': 'item-final', 'itemId': 'a1', 'patch': {'text': '好了'}},
        {'type': 'turn-end', 'status': 'ok', 'usage': {'durationMs': 104000, 'inputTokens': 10000, 'outputTokens': 2300}},
      ]).entries;
      final group = groupTurns(entries, conversationRunning: false).single;
      await tester.pumpWidget(_host(TurnSummaryCard(
        group,
        conversationId: 'c1',
        onRespond: (_, _) => fail('折叠条目不应回调'),
        conversationRunning: false,
      )));
      expect(find.text('已完成 · 1 次工具调用 · 1 条消息'), findsOneWidget);
      expect(find.text('1 分 44 秒 · 1 步 · 12.3k tokens'), findsOneWidget);
    });
  });
}
