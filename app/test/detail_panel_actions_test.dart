import 'package:fleet/state/detail_panel.dart';
import 'package:fleet/state/timeline.dart';
import 'package:fleet/ui/agents/diff_card.dart';
import 'package:flutter_test/flutter_test.dart';

import 'detail_panel_pump_fixture.dart';

void main() {
  group('DetailPanelBody', () {
    testWidgets('重命名按钮回调', (tester) async {
      var renamed = false;
      await dpPumpPanel(tester, onRename: () => renamed = true);
      await tester.tap(find.byTooltip('重命名对话'));
      expect(renamed, isTrue);
    });

    testWidgets('改动 tab：列出 path +n −m，点击弹窗展开 DiffCard', (tester) async {
      await dpPumpPanel(tester);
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
        ...dpEntries(),
        ...projectEvents([
          {'type': 'user-message', 'text': '再来'},
          {'type': 'turn-start'},
          {'type': 'item-start', 'itemId': 't2', 'kind': 'tool', 'toolName': 'Bash'},
          {
            'type': 'item-final',
            'itemId': 't2',
            'patch': {'status': 'done'},
          },
          {
            'type': 'turn-end',
            'status': 'ok',
            'usage': {'durationMs': 3000, 'inputTokens': 1000, 'outputTokens': 500},
          },
        ]).entries,
      ];
      await dpPumpPanel(tester, entries: entries);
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
      await dpPumpPanel(tester);
      await tester.tap(find.text('进度'));
      await tester.pumpAndSettle();
      expect(find.text('任务进度'), findsOneWidget);
      expect(find.text('1/2'), findsOneWidget);
      expect(find.text('读代码'), findsOneWidget);
      expect(find.text('改测试'), findsOneWidget);
    });

    testWidgets('无 usage / 无 Todo 时隐藏 chip，非法 tab 回落信息', (tester) async {
      await dpPumpPanel(tester, entries: dpEntries(withExtra: false, withUsage: false), initialTab: DetailTab.usage);
      expect(find.text('用量'), findsNothing);
      expect(find.text('进度'), findsNothing);
      expect(find.text('机器人'), findsOneWidget);
      // 无 usage：时长与速率显示「—」，不渲染已用 tokens 行
      expect(find.text('—'), findsNWidgets(2));
      expect(find.textContaining('已用'), findsNothing);
    });
  });
}
