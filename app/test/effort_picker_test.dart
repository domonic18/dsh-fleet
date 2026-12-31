import 'package:fleet/client/dto.dart';
import 'package:fleet/ui/agents/effort_picker.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

const _agent = CatalogItem(
  id: 'claude-code',
  kind: 'claude-code',
  label: 'Claude Code',
  available: true,
  permissionModes: ['default'],
  efforts: ['low', 'medium', 'high', 'xhigh', 'max'],
  defaultEffort: 'medium',
);

const _conversation = ConversationRecord(
  id: 'c1',
  workspaceId: 'w1',
  agentId: 'claude-code',
  kind: 'claude-code',
  title: '',
  createdAt: '2026-12-29T00:00:00.000Z',
  updatedAt: '2026-12-29T00:00:00.000Z',
  status: ConversationStatus.idle,
);

Widget _host({required String? current, required void Function(String?) onResult}) => MaterialApp(
  home: Scaffold(
    body: Builder(
      builder: (context) => TextButton(
        onPressed: () => showEffortPicker(
          context,
          anchor: const Rect.fromLTWH(20, 20, 120, 36),
          agent: _agent,
          current: current,
        ).then(onResult),
        child: const Text('open'),
      ),
    ),
  ),
);

Future<void> _tapLevel(WidgetTester tester, {required int index, required int count}) async {
  final rect = tester.getRect(find.byKey(const ValueKey('effort-slider')));
  final usable = rect.width - 26;
  final dx = rect.left + 13 + (count <= 1 ? 0 : index / (count - 1) * usable);
  await tester.tapAt(Offset(dx, rect.center.dy));
  await tester.pumpAndSettle();
}

void main() {
  test('effortLabel 中文标签；DSH 目录 name 优先；effectiveEffortLabel 回落默认', () {
    expect(effortLabel('low'), '低');
    expect(effortLabel('xhigh'), '极高');
    expect(effortLabel('max'), '最高');
    expect(effortLabel('custom', '自定义深度'), '自定义深度');
    expect(effortLabel('weird'), 'weird');
    expect(effectiveEffortLabel(_conversation, _agent), '中');
    const overridden = ConversationRecord(
      id: 'c1',
      workspaceId: 'w1',
      agentId: 'claude-code',
      kind: 'claude-code',
      title: '',
      createdAt: '2026-12-29T00:00:00.000Z',
      updatedAt: '2026-12-29T00:00:00.000Z',
      status: ConversationStatus.idle,
      effort: 'high',
    );
    expect(effectiveEffortLabel(overridden, _agent), '高');
  });

  testWidgets('思考深度滑杆：当前档位名/模型副标题/档位说明，点滑轨返回对应 id', (tester) async {
    Object? picked;
    await tester.pumpWidget(_host(current: 'high', onResult: (value) => picked = value));
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    expect(find.text('高'), findsOneWidget);
    expect(find.text('Claude Code'), findsOneWidget);
    expect(find.text('更充分的推理，耗时更长'), findsOneWidget);
    expect(find.text('切换后自下一条消息起生效'), findsOneWidget);
    expect(find.byTooltip('恢复默认'), findsOneWidget);

    await _tapLevel(tester, index: 4, count: 6);
    expect(picked, 'xhigh');
  });

  testWidgets('未指定档位停在「默认」并提示沿用 Agent 默认，点滑轨最左仍返回空串', (tester) async {
    Object? picked;
    await tester.pumpWidget(_host(current: null, onResult: (value) => picked = value));
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    expect(find.text('默认'), findsOneWidget);
    expect(find.text('沿用 Agent 默认（中）'), findsOneWidget);
    await _tapLevel(tester, index: 0, count: 6);
    expect(picked, '');
  });

  testWidgets('已选档位时点「恢复默认」返回空串', (tester) async {
    Object? picked;
    await tester.pumpWidget(_host(current: 'high', onResult: (value) => picked = value));
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('恢复默认'));
    await tester.pumpAndSettle();
    expect(picked, '');
  });
}
