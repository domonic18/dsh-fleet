import 'package:fleet/client/api.dart';
import 'package:fleet/client/dto.dart';
import 'package:fleet/client/dto_memory.dart';
import 'package:fleet/state/bot_memory.dart';
import 'package:fleet/ui/agents/list/bot_memory_page.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

const _bot = WorkspaceRecord(id: 'ws-1', path: '/tmp/bot', name: '我的机器人', addedAt: '2026-12-29T00:00:00.000Z');

BotMemory _memory(String content, {bool importsAgents = true}) => BotMemory(
  path: '/tmp/bot/AGENTS.md',
  exists: content.trim().isNotEmpty,
  content: content,
  claudeExists: true,
  claudeImportsAgents: importsAgents,
);

class _FakeMemory extends BotMemoryController {
  _FakeMemory(super.workspaceId, this.initial);

  final BotMemory initial;
  final saved = <String>[];

  @override
  Future<BotMemory> build() async => initial;

  @override
  Future<void> save(String content) async {
    saved.add(content);
    state = AsyncData(_memory(content));
  }
}

class _FailingMemory extends BotMemoryController {
  _FailingMemory(super.workspaceId);

  @override
  Future<BotMemory> build() async => throw ApiException(500, '工作区目录不存在');
}

Widget _host(BotMemoryController controller) => ProviderScope(
  key: UniqueKey(),
  overrides: [botMemoryProvider('ws-1').overrideWith(() => controller)],
  child: const MaterialApp(home: BotMemoryPage(bot: _bot)),
);

void _useTallViewport(WidgetTester tester) {
  tester.view.physicalSize = const Size(1000, 2400);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);
}

void main() {
  testWidgets('空记忆：空态行 + 计数 0；添加后列表出现条目并写入「## 记忆」小节', (tester) async {
    _useTallViewport(tester);
    final controller = _FakeMemory('ws-1', _memory(''));
    await tester.pumpWidget(_host(controller));
    await tester.pumpAndSettle();
    expect(find.text('还没有记忆'), findsOneWidget);
    expect(find.text('记忆 · 0 条 · 对新会话生效'), findsOneWidget);
    expect(find.text('尚未创建；添加记忆或编辑原文时创建'), findsOneWidget);
    expect(find.text('CLAUDE.md 还没有引用 AGENTS.md'), findsNothing);

    await tester.tap(find.byTooltip('添加记忆'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('添加'));
    await tester.pumpAndSettle();
    expect(find.text('记忆内容不能为空'), findsOneWidget);
    expect(controller.saved, isEmpty);

    await tester.enterText(find.byKey(const ValueKey('memory-entry-field')), '用 pnpm');
    await tester.tap(find.text('添加'));
    await tester.pumpAndSettle();
    expect(controller.saved, ['## 记忆\n\n- 用 pnpm\n']);
    expect(find.text('用 pnpm'), findsOneWidget);
    expect(find.text('记忆 · 1 条 · 对新会话生效'), findsOneWidget);
  });

  testWidgets('编辑与删除条目只改对应片段', (tester) async {
    _useTallViewport(tester);
    final controller = _FakeMemory('ws-1', _memory('# 项目\n\n- 一\n- 二\n'));
    await tester.pumpWidget(_host(controller));
    await tester.pumpAndSettle();

    await tester.tap(find.text('一'));
    await tester.pumpAndSettle();
    expect(find.text('编辑记忆'), findsOneWidget);
    await tester.enterText(find.byKey(const ValueKey('memory-entry-field')), '一改');
    await tester.tap(find.text('保存'));
    await tester.pumpAndSettle();
    expect(controller.saved, ['# 项目\n\n- 一改\n- 二\n']);
    expect(find.text('一改'), findsOneWidget);

    await tester.tap(find.text('二'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('memory-entry-delete')));
    await tester.pumpAndSettle();
    expect(controller.saved, ['# 项目\n\n- 一改\n- 二\n', '# 项目\n\n- 一改\n']);
    expect(find.text('二'), findsNothing);
    expect(find.text('记忆 · 1 条 · 对新会话生效'), findsOneWidget);
  });

  testWidgets('CLAUDE.md 未引用时给提示；编辑原文保存整份内容', (tester) async {
    _useTallViewport(tester);
    final controller = _FakeMemory('ws-1', _memory('- 一\n', importsAgents: false));
    await tester.pumpWidget(_host(controller));
    await tester.pumpAndSettle();
    expect(find.text('CLAUDE.md 还没有引用 AGENTS.md'), findsOneWidget);

    await tester.tap(find.text('AGENTS.md'));
    await tester.pumpAndSettle();
    expect(find.text('编辑原文 · AGENTS.md'), findsOneWidget);
    await tester.enterText(find.byKey(const ValueKey('memory-source-field')), '# 新原文\n');
    await tester.tap(find.text('保存'));
    await tester.pumpAndSettle();
    expect(controller.saved, ['# 新原文\n']);
    expect(find.text('CLAUDE.md 还没有引用 AGENTS.md'), findsNothing);
    expect(find.text('AGENTS.md 里没有顶层列表项'), findsOneWidget);
  });

  testWidgets('读取失败显示错误信息', (tester) async {
    _useTallViewport(tester);
    await tester.pumpWidget(_host(_FailingMemory('ws-1')));
    await tester.pumpAndSettle();
    expect(find.text('记忆读取失败'), findsOneWidget);
    expect(find.textContaining('工作区目录不存在'), findsOneWidget);
  });
}
