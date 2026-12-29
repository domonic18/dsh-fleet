import 'package:fleet/client/dto_mcp.dart';
import 'package:fleet/state/skills_state.dart';
import 'package:fleet/ui/dsh/dsh_skill_picker.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

const _skills = [
  SkillInfo(name: 'demo-skill', description: '演示技能', modelInvocable: true),
  SkillInfo(name: 'manual-only', description: '只能手动调用的技能', modelInvocable: false),
];

Widget _host() => ProviderScope(
  key: UniqueKey(),
  overrides: [skillsProvider.overrideWith((ref, sessionId) async => _skills)],
  child: MaterialApp(
    home: Scaffold(
      body: Builder(
        builder: (context) => TextButton(
          onPressed: () => showDshSkillPicker(context, anchor: const Rect.fromLTWH(20, 20, 120, 36), sessionId: 's-1'),
          child: const Text('open'),
        ),
      ),
    ),
  ),
);

void main() {
  test('insertSkillCommand 在光标处插入「/name 」，前后自动补空格', () {
    final empty = TextEditingController();
    insertSkillCommand(empty, 'demo');
    expect(empty.text, '/demo ');
    expect(empty.selection.baseOffset, 6);

    final middle = TextEditingController(text: 'hi world')
      ..selection = const TextSelection.collapsed(offset: 2);
    insertSkillCommand(middle, 'demo');
    expect(middle.text, 'hi /demo world');
    expect(middle.selection.baseOffset, 8);

    final afterSpace = TextEditingController(text: '看下 ')
      ..selection = const TextSelection.collapsed(offset: 3);
    insertSkillCommand(afterSpace, 'demo');
    expect(afterSpace.text, '看下 /demo ');

    // 无有效光标（未聚焦）落末尾
    final untouched = TextEditingController(text: 'hi');
    insertSkillCommand(untouched, 'demo');
    expect(untouched.text, 'hi /demo ');

    // 选中区被替换
    final replaced = TextEditingController(text: 'hello world')
      ..selection = const TextSelection(baseOffset: 6, extentOffset: 11);
    insertSkillCommand(replaced, 'demo');
    expect(replaced.text, 'hello /demo ');
  });

  testWidgets('技能菜单：列技能与手动标注，点选返回技能，脚注说明不自动发送', (tester) async {
    await tester.pumpWidget(_host());
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    expect(find.text('技能'), findsOneWidget);
    expect(find.text('/demo-skill'), findsOneWidget);
    expect(find.text('演示技能'), findsOneWidget);
    expect(find.text('手动'), findsOneWidget);
    expect(find.text('点选后插入输入框，不自动发送'), findsOneWidget);
  });
}
