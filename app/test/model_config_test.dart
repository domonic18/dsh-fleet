import 'package:fleet/client/dto.dart';
import 'package:fleet/state/agent_models.dart';
import 'package:fleet/state/dsh_state.dart';
import 'package:fleet/state/settings_state.dart';
import 'package:fleet/ui/agents/agent_actions.dart';
import 'package:fleet/ui/settings/model_config_section.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

const _builtin = AgentEntry(
  id: 'claude-code',
  kind: 'claude-code',
  label: 'Claude Code',
  command: 'claude',
  args: [],
  preset: false,
  defaultModel: 'sonnet',
  defaultPermissionMode: 'bypassPermissions',
);

const _acp = AgentEntry(id: 'mine', kind: 'acp', label: 'Mine', command: 'mine', args: ['acp'], preset: false);

const _codexWithEffort = AgentEntry(
  id: 'codex',
  kind: 'codex',
  label: 'Codex',
  command: 'codex',
  args: ['app-server'],
  preset: false,
  defaultModel: 'gpt',
  defaultEffort: 'high',
);

class _FakeDirectory extends AgentDirectoryNotifier {
  _FakeDirectory(this.data);

  final AgentDirectory data;
  final saved = <Map<String, dynamic>>[];

  @override
  Future<AgentDirectory> build() async => data;

  @override
  Future<void> saveAgent(Map<String, dynamic> input) async {
    saved.add(input);
  }
}

Widget _host() => ProviderScope(
  overrides: [
    agentDirectoryProvider.overrideWith(
      () => _FakeDirectory(const AgentDirectory(agents: [_builtin, _acp, _codexWithEffort], userIds: [], builtinIds: ['claude-code'])),
    ),
    agentModelsProvider.overrideWith((ref, agentId) async => const [AgentModel(id: 'opus'), AgentModel(id: 'sonnet')]),
    dshModelsProvider.overrideWith(
      (ref) async => const ModelsCatalog(
        defaultRef: DshModelRef(provider: 'gateway', model: 'DeepSeek-Flash'),
        routableProviders: ['gateway'],
        groups: [
          ProviderGroup(id: 'gateway', name: '演示网关', models: [ModelOption(id: 'DeepSeek-Flash', name: 'DeepSeek Flash')]),
        ],
      ),
    ),
  ],
  child: const MaterialApp(home: Scaffold(body: ModelConfigSection())),
);

void main() {
  test('agentDefaultModelPayload 保留条目字段，空串清除默认模型', () {
    expect(agentDefaultModelPayload(_builtin, 'opus'), {
      'id': 'claude-code',
      'label': 'Claude Code',
      'command': 'claude',
      'args': <String>[],
      'defaultPermissionMode': 'bypassPermissions',
      'defaultModel': 'opus',
    });
    expect(agentDefaultModelPayload(_builtin, ''), {
      'id': 'claude-code',
      'label': 'Claude Code',
      'command': 'claude',
      'args': <String>[],
      'defaultPermissionMode': 'bypassPermissions',
    });
  });

  test('agentDefaultModelPayload 保留已有默认思考深度，传空串清除', () {
    expect(agentDefaultModelPayload(_codexWithEffort, 'gpt'), containsPair('defaultEffort', 'high'));
    expect(agentDefaultModelPayload(_codexWithEffort, 'gpt', defaultEffort: 'low'), containsPair('defaultEffort', 'low'));
    expect(agentDefaultModelPayload(_codexWithEffort, 'gpt', defaultEffort: '').containsKey('defaultEffort'), isFalse);
  });

  testWidgets('模型配置页列出非 ACP Agent 默认模型与 DeepSeek 原生默认路由，可改/清默认模型与思考深度', (tester) async {
    await tester.pumpWidget(_host());
    await tester.pumpAndSettle();
    final titleStyle = Theme.of(tester.element(find.byType(ModelConfigSection))).textTheme.titleLarge;
    expect(
      find.byWidgetPredicate((w) => w is Text && w.data == '模型配置' && w.style == titleStyle),
      findsOneWidget,
    );
    expect(find.text('Agent 默认模型'), findsOneWidget);
    expect(find.text('Claude Code'), findsOneWidget);
    expect(find.text('默认模型：sonnet'), findsOneWidget);
    expect(find.text('默认模型：gpt · 思考深度：高'), findsOneWidget);
    expect(find.text('Mine'), findsNothing);
    expect(find.text('DeepSeek 原生'), findsNWidgets(2));
    expect(find.text('默认模型 gateway/DeepSeek-Flash · 1 个可选模型'), findsOneWidget);

    await tester.tap(find.text('Claude Code'));
    await tester.pumpAndSettle();
    expect(find.text('默认模型 · Claude Code'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('sonnet')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('opus').last);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('default-effort-claude-code')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('高').last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('保存'));
    await tester.pumpAndSettle();
    final container = ProviderScope.containerOf(tester.element(find.byType(ModelConfigSection)));
    final notifier = container.read(agentDirectoryProvider.notifier) as _FakeDirectory;
    expect(notifier.saved.single, {
      'id': 'claude-code',
      'label': 'Claude Code',
      'command': 'claude',
      'args': <String>[],
      'defaultPermissionMode': 'bypassPermissions',
      'defaultModel': 'opus',
      'defaultEffort': 'high',
    });

    // 清掉默认模型与默认思考深度：恢复 CLI 默认
    await tester.tap(find.text('Claude Code'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('sonnet')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('无（用 CLI 自身默认）').last);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('default-effort-claude-code')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('无（用 CLI 自身默认）').last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('保存'));
    await tester.pumpAndSettle();
    expect(notifier.saved, hasLength(2));
    expect(notifier.saved.last.containsKey('defaultModel'), isFalse);
    expect(notifier.saved.last.containsKey('defaultEffort'), isFalse);
  });
}
