import 'package:fleet/client/dto.dart';
import 'package:fleet/ui/agents/conversation_header.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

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
  efforts: ['low', 'medium', 'high', 'xhigh', 'max'],
  defaultModel: 'sonnet',
  defaultPermissionMode: 'plan',
);

void main() {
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

  testWidgets('ConversationHeader 思考深度胶囊：有回调且 Agent 支持思考深度时显示并回传锚点', (tester) async {
    Rect? effortAnchor;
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
            onTogglePanel: () {},
            onModel: (_) {},
            onEffort: (anchor) => effortAnchor = anchor,
          ),
        ),
      ),
    );
    expect(find.byIcon(Icons.psychology_outlined), findsOneWidget);
    expect(find.text('默认'), findsOneWidget);
    await tester.tap(find.byIcon(Icons.psychology_outlined));
    expect(effortAnchor, isNotNull);
  });

  testWidgets('ConversationHeader 无 onEffort 回调时不显示思考深度胶囊', (tester) async {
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
            onTogglePanel: () {},
            onModel: (_) {},
          ),
        ),
      ),
    );
    expect(find.byIcon(Icons.psychology_outlined), findsNothing);
  });
}
