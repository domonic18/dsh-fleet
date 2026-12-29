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
  status: 'idle',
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
      status: 'idle',
      effort: 'high',
    );
    expect(effectiveEffortLabel(overridden, _agent), '高');
  });

  testWidgets('思考深度菜单：分段胶囊展示默认与各档位，点选返回 id', (tester) async {
    Object? picked;
    await tester.pumpWidget(_host(current: 'high', onResult: (value) => picked = value));
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    expect(find.text('思考深度'), findsOneWidget);
    expect(find.text('默认'), findsOneWidget);
    expect(find.text('低'), findsOneWidget);
    expect(find.text('中'), findsOneWidget);
    expect(find.text('高'), findsOneWidget);
    expect(find.text('极高'), findsOneWidget);
    expect(find.text('切换后自下一条消息起生效'), findsOneWidget);

    await tester.tap(find.text('极高'));
    await tester.pumpAndSettle();
    expect(picked, 'xhigh');
  });

  testWidgets('选「默认」返回空串（恢复默认）', (tester) async {
    Object? picked;
    await tester.pumpWidget(_host(current: 'high', onResult: (value) => picked = value));
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('默认'));
    await tester.pumpAndSettle();
    expect(picked, '');
  });
}
