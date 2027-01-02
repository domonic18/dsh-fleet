import 'package:fleet/client/dto_dsh.dart';
import 'package:fleet/client/dto_mcp.dart';
import 'package:fleet/state/dsh_state.dart';
import 'package:fleet/state/skills_state.dart';
import 'package:fleet/ui/settings/skill_section.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

const _sessions = [
  SessionSummary(sessionId: 's-engine-1', title: '引擎会话', cwd: '/work/a'),
  SessionSummary(sessionId: 's-2', cwd: '/work/b'),
];

const _skills = [
  SkillInfo(name: 'manual-only', description: '只能手动调用的技能', modelInvocable: false),
  SkillInfo(
    name: 'demo-skill',
    description: '演示技能',
    whenToUse: '演示时用',
    path: '/skills/demo/SKILL.md',
    modelInvocable: true,
  ),
];

class _FakeDsh extends DshStateController {
  _FakeDsh(this.sessions);

  final List<SessionSummary> sessions;

  @override
  Future<DshState> build() async => DshState(engine: 'ready', sessions: sessions, source: 'engine');
}

Widget _host({List<SessionSummary> sessions = _sessions}) => ProviderScope(
  key: UniqueKey(),
  overrides: [
    dshStateProvider.overrideWith(() => _FakeDsh(sessions)),
    skillsProvider.overrideWith((ref, sessionId) async => sessionId == 's-engine-1' ? _skills : const <SkillInfo>[]),
  ],
  child: const MaterialApp(home: Scaffold(body: SkillSection())),
);

void main() {
  testWidgets('默认选首个 DSH 会话列技能：手动项标注，点行开详情弹窗', (tester) async {
    await tester.pumpWidget(_host());
    await tester.pumpAndSettle();
    expect(find.text('引擎会话'), findsOneWidget);
    expect(find.text('/demo-skill'), findsOneWidget);
    expect(find.text('演示技能'), findsOneWidget);
    expect(find.text('/manual-only'), findsOneWidget);
    expect(find.text('仅手动'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('skill-demo-skill')));
    await tester.pumpAndSettle();
    expect(find.text('何时使用'), findsOneWidget);
    expect(find.text('演示时用'), findsOneWidget);
    expect(find.text('/skills/demo/SKILL.md'), findsOneWidget);
    expect(find.textContaining('模型可自动调用'), findsOneWidget);
    await tester.tap(find.text('关闭'));
    await tester.pumpAndSettle();
    expect(find.text('何时使用'), findsNothing);
  });

  testWidgets('切换会话后按新会话重取技能目录；无技能时显示空提示', (tester) async {
    await tester.pumpWidget(_host());
    await tester.pumpAndSettle();
    await tester.tap(find.text('当前会话'));
    await tester.pumpAndSettle();
    expect(find.text('会话'), findsNWidgets(2));
    await tester.tap(find.text('s-2').last);
    await tester.pumpAndSettle();
    expect(find.text('/demo-skill'), findsNothing);
    expect(find.text('该会话没有可用技能'), findsOneWidget);
  });

  testWidgets('没有 DSH 会话时提示先新建', (tester) async {
    await tester.pumpWidget(_host(sessions: const []));
    await tester.pumpAndSettle();
    expect(find.text('还没有 DSH 会话'), findsOneWidget);
    expect(find.text('选择会话后查看技能'), findsOneWidget);
  });
}
