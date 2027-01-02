import 'package:fleet/client/dto.dart';
import 'package:fleet/state/agent_models.dart';
import 'package:fleet/ui/agents/anchored_picker.dart';
import 'package:fleet/ui/agents/model_picker.dart';
import 'package:fleet/ui/agents/mode_picker.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

const _agent = CatalogItem(
  id: 'claude-code',
  kind: 'claude-code',
  label: 'Claude Code',
  available: true,
  permissionModes: ['default', 'plan', 'bypassPermissions'],
  defaultModel: 'sonnet',
  defaultPermissionMode: 'default',
);

final _modelsOverride = agentModelsProvider.overrideWith(
  (ref, agentId) async => const [AgentModel(id: 'sonnet'), AgentModel(id: 'opus')],
);

Widget _pickerHost({required Rect anchor, required void Function(String?) onResult}) => MaterialApp(
  home: Scaffold(
    body: Builder(
      builder: (context) => TextButton(
        onPressed: () => showAnchoredPicker<String>(
          context,
          anchor: anchor,
          title: '模型',
          children: [
            Builder(
              builder: (context) =>
                  ListTile(dense: true, title: const Text('opus'), onTap: () => Navigator.of(context).pop('opus')),
            ),
          ],
        ).then(onResult),
        child: const Text('open'),
      ),
    ),
  ),
);

void main() {
  testWidgets('锚定菜单在锚点下方展开，宽度取 minWidth，点选返回值并关闭', (tester) async {
    Object? picked;
    await tester.pumpWidget(
      _pickerHost(anchor: const Rect.fromLTWH(20, 20, 120, 36), onResult: (value) => picked = value),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    final rect = tester.getRect(find.byType(PickerMenu));
    expect(rect.top, closeTo(60, 1));
    expect(rect.left, closeTo(20, 1));
    expect(rect.width, closeTo(280, 1));

    await tester.tap(find.text('opus'));
    await tester.pumpAndSettle();
    expect(picked, 'opus');
    expect(find.byType(PickerMenu), findsNothing);
  });

  testWidgets('锚点贴底时菜单向上翻开，底边贴锚点上方；点遮罩关闭', (tester) async {
    Object? picked = 'sentinel';
    await tester.pumpWidget(
      _pickerHost(anchor: const Rect.fromLTWH(20, 560, 120, 32), onResult: (value) => picked = value),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    final rect = tester.getRect(find.byType(PickerMenu));
    expect(rect.bottom, lessThanOrEqualTo(557));
    expect(rect.top, greaterThan(0));

    await tester.tapAt(const Offset(1, 1));
    await tester.pumpAndSettle();
    expect(picked, isNull);
    expect(find.byType(PickerMenu), findsNothing);
  });

  testWidgets('模型菜单：默认项打勾、目录项、自定义入口；点目录项返回模型 id', (tester) async {
    Object? picked;
    await tester.pumpWidget(
      ProviderScope(
        overrides: [_modelsOverride],
        child: MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (context) => TextButton(
                onPressed: () => showModelPicker(
                  context,
                  anchor: const Rect.fromLTWH(20, 20, 120, 36),
                  agent: _agent,
                  current: null,
                ).then((value) => picked = value),
                child: const Text('open'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    expect(find.text('模型'), findsOneWidget);
    expect(find.text('默认（sonnet）'), findsOneWidget);
    expect(find.text('切换后自下一条消息起生效'), findsOneWidget);
    expect(find.byIcon(Icons.check), findsOneWidget);
    expect(find.text('自定义…'), findsOneWidget);

    await tester.tap(find.text('opus'));
    await tester.pumpAndSettle();
    expect(picked, 'opus');
  });

  testWidgets('权限菜单：带中文说明，高危模式二次确认后才返回', (tester) async {
    Object? picked;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () => showModePicker(
                context,
                anchor: const Rect.fromLTWH(20, 20, 120, 36),
                agent: _agent,
                current: 'plan',
              ).then((value) => picked = value),
              child: const Text('open'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    expect(find.text('权限模式'), findsOneWidget);
    expect(find.text('只读规划，不执行任何修改'), findsOneWidget);
    expect(find.text('跳过全部权限确认，任何操作直接执行'), findsOneWidget);

    await tester.tap(find.text('bypassPermissions'));
    await tester.pumpAndSettle();
    expect(find.text('启用高风险模式'), findsOneWidget);
    await tester.tap(find.text('仍要启用'));
    await tester.pumpAndSettle();
    expect(picked, 'bypassPermissions');
  });
}
