import 'package:fleet/client/prefs.dart';
import 'package:fleet/state/detail_data.dart';
import 'package:fleet/state/detail_panel.dart';
import 'package:fleet/state/timeline.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

List<TimelineEntry> _entries({bool withUsage = true}) => projectEvents([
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
    final data = DetailData.from(entries, conversationRunning: false);
    expect(data.turns, 2);
    expect(data.tools, 3);
    expect(data.totalUsage?.durationMs, 15000);
    expect(data.totalUsage?.totalTokens, 1650);
    expect(data.totalUsage?.costUsd, closeTo(0.05, 1e-9));

    final bare = DetailData.from(_entries(withUsage: false), conversationRunning: false);
    expect(bare.hasUsage, isFalse);
    expect(bare.totalUsage, isNull);
  });

  test('detailPanelProvider 默认展开；开关与 tab 落 prefs，重建容器（= 刷新页面）后沿用', () {
    writePref('fleet.detailPanelOpen', '');
    writePref('fleet.detailPanelTab', '');
    addTearDown(() {
      writePref('fleet.detailPanelOpen', '');
      writePref('fleet.detailPanelTab', '');
    });
    final container = ProviderContainer();
    addTearDown(container.dispose);
    expect(container.read(detailPanelProvider).open, isTrue);
    expect(container.read(detailPanelProvider).tab, DetailTab.info);
    container.read(detailPanelProvider.notifier).close();
    expect(container.read(detailPanelProvider).open, isFalse);
    expect(readPref('fleet.detailPanelOpen'), '0');
    container.read(detailPanelProvider.notifier).toggle();
    expect(container.read(detailPanelProvider).open, isTrue);
    container.read(detailPanelProvider.notifier).selectTab(DetailTab.usage);
    expect(container.read(detailPanelProvider).tab, DetailTab.usage);
    expect(readPref('fleet.detailPanelTab'), DetailTab.usage.name);

    final again = ProviderContainer();
    addTearDown(again.dispose);
    expect(again.read(detailPanelProvider).open, isTrue);
    expect(again.read(detailPanelProvider).tab, DetailTab.usage);
    again.read(detailPanelProvider.notifier).setOpen(false);
    expect(readPref('fleet.detailPanelOpen'), '0');
    expect(again.read(detailPanelProvider).tab, DetailTab.usage);
  });
}
