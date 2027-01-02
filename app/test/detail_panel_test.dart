import 'package:fleet/client/dto.dart';
import 'package:fleet/state/detail_panel.dart';
import 'package:fleet/ui/agents/detail/detail_panel.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'detail_panel_pump_fixture.dart';

void main() {
  group('DetailPanelBody', () {
    testWidgets('信息 tab：标题、统计卡、可点行与次要信息', (tester) async {
      await dpPumpPanel(tester);
      // 标题与关闭钮在标题栏右段（DetailPanelHeader），面板自身从 Agent 行开始
      expect(find.text('对话详情'), findsNothing);
      expect(find.byTooltip('关闭详情面板'), findsNothing);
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
      expect(find.text('机器人'), findsOneWidget);
      expect(find.text('demo'), findsOneWidget);
      expect(find.text('模型'), findsOneWidget);
      expect(find.text('claude-opus-4-7'), findsOneWidget);
      expect(find.text('思考深度'), findsOneWidget);
      expect(find.text('默认'), findsOneWidget);
      expect(find.text('权限模式'), findsOneWidget);
      expect(find.text('plan'), findsOneWidget);
      expect(find.text('Agent 设置'), findsOneWidget);
      // 次要信息（新增思考深度行后状态卡位于首屏之外）
      await tester.scrollUntilVisible(find.text('空闲'), 100, scrollable: find.byType(Scrollable).first);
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
      await dpPumpPanel(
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
      await dpPumpPanel(tester, conversationRunning: true, onPickModel: (anchor) => runningAnchor = anchor);
      await tester.tap(find.text('模型'));
      await tester.pump();
      expect(runningAnchor, isNull);
      expect(find.text('模型'), findsOneWidget);
    });

    testWidgets('无回调时隐藏模型/思考深度/权限模式/Agent 设置行', (tester) async {
      var tab = DetailTab.info;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SizedBox(
              width: 300,
              height: 580,
              child: StatefulBuilder(
                builder: (context, setState) => DetailPanelBody(
                  conversation: dpConversation,
                  agent: dpAgent,
                  workspaceName: 'demo',
                  entries: dpEntries(),
                  conversationRunning: false,
                  tab: tab,
                  onTab: (next) => setState(() => tab = next),
                  onRename: () {},
                ),
              ),
            ),
          ),
        ),
      );
      expect(find.text('机器人'), findsOneWidget);
      expect(find.text('模型'), findsNothing);
      expect(find.text('思考深度'), findsNothing);
      expect(find.text('权限模式'), findsNothing);
      expect(find.text('Agent 设置'), findsNothing);
    });

    testWidgets('思考深度行：显示对话覆盖值，点击回传锚点，运行中不可点', (tester) async {
      const effortConversation = ConversationRecord(
        id: 'c1',
        workspaceId: 'w1',
        agentId: 'claude-code',
        kind: 'claude-code',
        title: '修一个 bug',
        createdAt: '2026-12-28T01:00:00.000Z',
        updatedAt: '2026-12-28T02:00:00.000Z',
        status: ConversationStatus.idle,
        effort: 'high',
      );
      Rect? anchor;
      await dpPumpPanel(tester, conversation: effortConversation, onPickEffort: (value) => anchor = value);
      expect(find.text('思考深度'), findsOneWidget);
      expect(find.text('高'), findsOneWidget);
      await tester.tap(find.text('思考深度'));
      await tester.pump();
      expect(anchor, isNotNull);

      Rect? runningAnchor;
      await dpPumpPanel(
        tester,
        conversation: effortConversation,
        conversationRunning: true,
        onPickEffort: (value) => runningAnchor = value,
      );
      await tester.tap(find.text('思考深度'));
      await tester.pump();
      expect(runningAnchor, isNull);
      expect(find.text('高'), findsOneWidget);
    });

    testWidgets('版本行：catalog 带 version 时显示，缺省隐藏', (tester) async {
      const versioned = CatalogItem(
        id: 'claude-code',
        kind: 'claude-code',
        label: 'Claude Code',
        available: true,
        permissionModes: ['default', 'plan'],
        efforts: ['low', 'medium', 'high', 'xhigh', 'max'],
        defaultModel: 'sonnet',
        defaultPermissionMode: 'plan',
        version: '2.1.123',
      );
      await dpPumpPanel(tester, agent: versioned);
      await tester.scrollUntilVisible(find.text('2.1.123'), 100, scrollable: find.byType(Scrollable).first);
      expect(find.text('版本'), findsOneWidget);
      expect(find.text('2.1.123'), findsOneWidget);

      await dpPumpPanel(tester);
      await tester.scrollUntilVisible(find.text('空闲'), 100, scrollable: find.byType(Scrollable).first);
      expect(find.text('版本'), findsNothing);
    });
  });
}
