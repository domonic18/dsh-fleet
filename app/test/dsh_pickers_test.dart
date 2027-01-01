import 'package:fleet/client/dto_dsh.dart';
import 'package:fleet/ui/dsh/dsh_picker_labels.dart';
import 'package:fleet/ui/dsh/dsh_pickers.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

const _catalog = ModelsCatalog(
  defaultRef: DshModelRef(provider: 'deepseek', model: 'chat'),
  routableProviders: ['deepseek', 'other'],
  groups: [
    ProviderGroup(
      id: 'deepseek',
      name: 'DeepSeek',
      models: [
        ModelOption(
          id: 'chat',
          name: 'DeepSeek Chat',
          efforts: [
            DshEffort(id: 'low', name: '低'),
            DshEffort(id: 'high', name: '高'),
          ],
          defaultEffort: 'low',
        ),
        ModelOption(id: 'reasoner', name: 'DeepSeek Reasoner'),
      ],
    ),
    ProviderGroup(
      id: 'other',
      name: 'Other',
      models: [ModelOption(id: 'x', name: 'X')],
    ),
  ],
);

const _permissions = DshPermissionCatalog(
  options: [
    DshPermissionOption(value: 'default', name: '默认'),
    DshPermissionOption(value: 'danger-full-access', name: '完全访问', description: '不询问直接执行'),
  ],
  defaultPreset: 'default',
);

void main() {
  group('dsh 标签折算', () {
    test('模型：目录名优先，未命中回落 model id，无信息时为引擎默认', () {
      expect(dshModelLabel(null, null), '引擎默认');
      expect(dshModelLabel(_catalog, null), 'DeepSeek Chat');
      expect(dshModelLabel(_catalog, const DshModelRef(provider: 'other', model: 'x')), 'X');
      expect(dshModelLabel(_catalog, const DshModelRef(provider: 'other', model: 'missing')), 'missing');
      expect(dshModelLabel(null, const DshModelRef(provider: 'p', model: 'm')), 'm');
    });

    test('思考深度：档位取当前模型目录，未指定时显示默认', () {
      expect(dshEffortsFor(_catalog, null).map((effort) => effort.id), ['low', 'high']);
      expect(dshEffortsFor(_catalog, const DshModelRef(provider: 'deepseek', model: 'reasoner')), isEmpty);
      expect(dshEffortsFor(null, const DshModelRef(provider: 'deepseek', model: 'chat')), isEmpty);

      expect(dshEffortLabel(_catalog, null), '默认');
      expect(dshEffortLabel(_catalog, const DshModelRef(provider: 'deepseek', model: 'chat')), '默认');
      expect(
        dshEffortLabel(_catalog, const DshModelRef(provider: 'deepseek', model: 'chat', reasoningEffort: 'high')),
        '高',
      );
      expect(
        dshEffortLabel(_catalog, const DshModelRef(provider: 'deepseek', model: 'chat', reasoningEffort: 'unknown')),
        'unknown',
      );
    });

    test('权限模式：按预设 id 取目录名，缺失回落目录默认与 id', () {
      expect(dshPermissionLabel(_permissions, null), '默认');
      expect(dshPermissionLabel(_permissions, 'danger-full-access'), '完全访问');
      expect(dshPermissionLabel(_permissions, 'custom'), 'custom');
      expect(dshPermissionLabel(null, null), '默认权限');
      expect(dshPermissionLabel(null, 'default'), 'default');
    });

    test('时间戳格式化：缺失为零值回退「—」，正常值输出本地时刻', () {
      expect(formatDshTime(null), '—');
      expect(formatDshTime(0), '—');
      expect(formatDshTime(1700000000000), matches(RegExp(r'^\d{4}-\d{2}-\d{2} \d{2}:\d{2}:\d{2}$')));
    });
  });

  testWidgets('DSH 思考深度滑杆：档位取目录 name，副标题为模型名，点滑轨返回 id', (tester) async {
    Object? picked;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () => showDshEffortPicker(
                context,
                anchor: const Rect.fromLTWH(20, 20, 120, 36),
                efforts: const [
                  DshEffort(id: 'low', name: '低'),
                  DshEffort(id: 'high', name: '高'),
                ],
                current: 'low',
                subtitle: 'DeepSeek Chat',
              ).then((value) => picked = value),
              child: const Text('open'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    expect(find.text('低'), findsOneWidget);
    expect(find.text('DeepSeek Chat'), findsOneWidget);
    expect(find.text('轻量思考，响应更快'), findsOneWidget);

    final track = tester.getRect(find.byKey(const ValueKey('effort-slider')));
    // 档位 [默认, 低, 高]，点最右端（高）
    await tester.tapAt(Offset(track.right - 13, track.center.dy));
    await tester.pumpAndSettle();
    expect(picked, 'high');
  });
}
