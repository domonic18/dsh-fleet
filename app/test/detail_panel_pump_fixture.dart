import 'package:fleet/client/dto.dart';
import 'package:fleet/state/detail_panel.dart';
import 'package:fleet/state/timeline.dart';
import 'package:fleet/ui/agents/detail/detail_panel.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

const dpConversation = ConversationRecord(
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

const dpAgent = CatalogItem(
  id: 'claude-code',
  kind: 'claude-code',
  label: 'Claude Code',
  available: true,
  permissionModes: ['default', 'plan'],
  efforts: ['low', 'medium', 'high', 'xhigh', 'max'],
  defaultModel: 'sonnet',
  defaultPermissionMode: 'plan',
);

List<TimelineEntry> dpEntries({bool withExtra = true, bool withUsage = true}) => projectEvents([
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
  {
    'type': 'item-final',
    'itemId': 't1',
    'patch': {'status': 'done'},
  },
  if (withExtra) ...[
    {
      'type': 'item-start',
      'itemId': 'td',
      'kind': 'tool',
      'toolName': 'TodoWrite',
      'input': '{"todos":[{"content":"读代码","status":"completed"},{"content":"改测试","status":"in_progress"}]}',
    },
    {
      'type': 'item-final',
      'itemId': 'td',
      'patch': {'status': 'done'},
    },
    {'type': 'item-start', 'itemId': 'ap', 'kind': 'approval', 'title': '审批'},
    {
      'type': 'item-final',
      'itemId': 'ap',
      'patch': {'status': 'resolved'},
    },
    {'type': 'item-start', 'itemId': 'q1', 'kind': 'question'},
    {
      'type': 'item-final',
      'itemId': 'q1',
      'patch': {'status': 'answered'},
    },
  ],
  {'type': 'item-start', 'itemId': 'a1', 'kind': 'assistant'},
  {
    'type': 'item-final',
    'itemId': 'a1',
    'patch': {'text': '好了'},
  },
  {
    'type': 'turn-end',
    'status': 'ok',
    if (withUsage) 'usage': {'durationMs': 12000, 'inputTokens': 100, 'outputTokens': 50, 'costUsd': 0.05},
  },
]).entries;

Future<void> dpPumpPanel(
  WidgetTester tester, {
  DetailTab initialTab = DetailTab.info,
  List<TimelineEntry>? entries,
  ConversationRecord conversation = dpConversation,
  CatalogItem agent = dpAgent,
  VoidCallback? onRename,
  bool conversationRunning = false,
  void Function(Rect anchor)? onPickModel,
  void Function(Rect anchor)? onPickMode,
  void Function(Rect anchor)? onPickEffort,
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
                conversation: conversation,
                agent: agent,
                workspaceName: 'demo',
                entries: entries ?? dpEntries(),
                conversationRunning: conversationRunning,
                tab: tab,
                onTab: (next) => setState(() => tab = next),
                onRename: onRename ?? () {},
                onPickModel: onPickModel ?? (_) {},
                onPickMode: onPickMode ?? (_) {},
                onPickEffort: onPickEffort ?? (_) {},
                onOpenAgentSettings: onOpenAgentSettings ?? (_) {},
              ),
            ),
          ),
        ),
      ),
    ),
  );
}
