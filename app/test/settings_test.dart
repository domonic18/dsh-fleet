import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:fleet/client/dto.dart';
import 'package:fleet/client/prefs.dart';
import 'package:fleet/state/agent_install.dart';
import 'package:fleet/state/settings_state.dart';
import 'package:fleet/ui/agents/capsules.dart';
import 'package:fleet/ui/agents/agent_edit_dialog.dart';
import 'package:fleet/ui/agents/agent_settings_page.dart';
import 'package:fleet/ui/dsh/dsh_settings_page.dart';
import 'package:fleet/ui/settings/agent_config_section.dart';
import 'package:fleet/ui/settings/settings_page.dart';

import 'settings_fixture.dart';

void main() {
  testWidgets('Agent 配置分区列出目录条目：可用性、启动命令', (tester) async {
    await tester.pumpWidget(settingsHost(const AgentConfigSection(), settingsDirectory()));
    await tester.pumpAndSettle();
    expect(find.text('Claude Code'), findsOneWidget);
    expect(find.text('Claude Code · claude'), findsOneWidget);
    expect(find.text('mine · ACP · mine acp'), findsOneWidget);
    // 非用户管理的条目只有「编辑」
    await openAgentMenu(tester, 'claude-code');
    expect(find.text('编辑'), findsOneWidget);
    expect(find.text('恢复默认'), findsNothing);
    expect(find.text('删除'), findsNothing);
  });
  testWidgets('点 Agent 行推入 Agent 设置页，左上角返回回到列表', (tester) async {
    final app = FakeSettingsApp();
    await tester.pumpWidget(settingsHost(const AgentConfigSection(), settingsDirectory(), app: app, installs: FakeSettingsInstalls(app)));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('agent-row-claude-code')));
    await tester.pumpAndSettle();
    expect(find.byType(AgentSettingsPage), findsOneWidget);
    expect(find.text('新对话默认值'), findsOneWidget);
    await tester.tap(find.byTooltip('返回'));
    await tester.pumpAndSettle();
    expect(find.byType(AgentSettingsPage), findsNothing);
    expect(find.text('Agent 目录'), findsOneWidget);
  });

  testWidgets('设置页两栏：左侧分区菜单，默认 Agent 配置，切分区换内容', (tester) async {
    await tester.pumpWidget(settingsHost(const SettingsPage(), settingsDirectory()));
    await tester.pumpAndSettle();
    expect(find.text('Agent 目录'), findsOneWidget);
    expect(find.text('Claude Code'), findsOneWidget);
    expect(find.text('可用 · 0.3.0-rc.4'), findsNothing);

    await tester.tap(find.text('模型与 API'));
    await tester.pumpAndSettle();
    expect(find.text('外部 Agent 默认模型'), findsOneWidget);
    expect(find.text('Agent 目录'), findsNothing);

    await tester.tap(find.text('关于'));
    await tester.pumpAndSettle();
    // 关于页：应用版本（版本 · 提交号）与 DSH 引擎行（中文状态 + 版本，点击推入 DSH 设置页）
    expect(find.text('应用版本'), findsOneWidget);
    expect(find.text('0.1.0 · abc1234'), findsOneWidget);
    expect(find.text('可用 · 0.3.0-rc.4'), findsOneWidget);
    expect(find.text('/data'), findsOneWidget);
    expect(find.text('/home'), findsOneWidget);
    await tester.tap(find.text('DSH 引擎'));
    await tester.pumpAndSettle();
    expect(find.byType(DshSettingsPage), findsOneWidget);
    await tester.tap(find.byTooltip('返回'));
    await tester.pumpAndSettle();
    expect(find.text('DSH 引擎'), findsOneWidget);
  });

  testWidgets('设置页侧栏收起偏好：分区菜单不渲染，内容区照常', (tester) async {
    writePref('fleet.sidebarCollapsed', '1');
    await tester.pumpWidget(settingsHost(const SettingsPage(), settingsDirectory()));
    await tester.pumpAndSettle();
    expect(find.text('外观'), findsNothing);
    expect(find.text('Agent 目录'), findsOneWidget);
    writePref('fleet.sidebarCollapsed', '0');
  });

  testWidgets('内置覆盖条目可恢复默认，自定义条目可删除', (tester) async {
    final data = settingsDirectory(userIds: ['claude-code', 'mine']);
    await tester.pumpWidget(settingsHost(const AgentConfigSection(), data));
    await tester.pumpAndSettle();
    await openAgentMenu(tester, 'claude-code');
    await tester.tap(find.text('恢复默认'));
    await tester.pumpAndSettle();
    expect(find.text('恢复默认？'), findsOneWidget);
    await tester.tap(find.text('恢复默认').last);
    await tester.pumpAndSettle();
    await openAgentMenu(tester, 'mine');
    await tester.tap(find.text('删除'));
    await tester.pumpAndSettle();
    expect(find.text('删除 Agent？'), findsOneWidget);
    await tester.tap(find.text('删除').last);
    await tester.pumpAndSettle();
    final container = ProviderScope.containerOf(tester.element(find.byType(AgentConfigSection)));
    final notifier = container.read(agentDirectoryProvider.notifier) as FakeSettingsDirectory;
    expect(notifier.removed, ['claude-code', 'mine']);
  });

  testWidgets('编辑对话框：新建带类型，已有条目锁 id 与类型', (tester) async {
    Map<String, dynamic>? payload;
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: Builder(
          builder: (context) => TextButton(
            onPressed: () async => payload = await showAgentEditDialog(context),
            child: const Text('open'),
          ),
        ),
      ),
    ));
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('保存'));
    await tester.pump();
    expect(find.text('1-64 位字母、数字、- 或 _'), findsOneWidget);
    expect(find.text('名称不能为空'), findsOneWidget);
    expect(find.text('启动命令不能为空'), findsOneWidget);
    await tester.enterText(find.byType(TextFormField).at(0), 'my-agent');
    await tester.enterText(find.byType(TextFormField).at(1), '我的');
    await tester.enterText(find.byType(TextFormField).at(2), 'node');
    await tester.enterText(find.byType(TextFormField).at(3), '--verbose\nserve');
    await tester.enterText(find.byType(TextFormField).at(4), 'opus\nsonnet');
    await tester.pump();
    await tester.tap(find.text('保存'));
    await tester.pumpAndSettle();
    expect(payload, {'id': 'my-agent', 'label': '我的', 'command': 'node', 'args': ['--verbose', 'serve'], 'kind': 'claude-code', 'models': ['opus', 'sonnet']});

    payload = null;
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    expect(find.text('添加 Agent'), findsOneWidget);
    await tester.tap(find.text('取消'));
    await tester.pumpAndSettle();
    expect(find.text('添加 Agent'), findsNothing);
    expect(payload, isNull);
  });

  testWidgets('编辑已有条目：默认模型回显与锁定字段', (tester) async {
    Map<String, dynamic>? payload;
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: Builder(
          builder: (context) => TextButton(
            onPressed: () async => payload = await showAgentEditDialog(context, existing: settingsBuiltin),
            child: const Text('open'),
          ),
        ),
      ),
    ));
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    expect(find.text('编辑 Agent'), findsOneWidget);
    expect(find.text('id'), findsNothing);
    expect(find.text('类型'), findsOneWidget);
    final nameField = tester.widget<TextFormField>(find.byType(TextFormField).at(0));
    expect(nameField.controller?.text, 'Claude Code');
    expect(find.text('sonnet'), findsWidgets);
    await tester.tap(find.text('保存'));
    await tester.pumpAndSettle();
    expect(payload, {
      'id': 'claude-code',
      'label': 'Claude Code',
      'command': 'claude',
      'args': [],
      'defaultModel': 'sonnet',
      'defaultPermissionMode': 'bypassPermissions',
    });
  });

  testWidgets('编辑已有条目：id 与类型不同时仍锁定展示 id 字段', (tester) async {
    Map<String, dynamic>? payload;
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: Builder(
          builder: (context) => TextButton(
            onPressed: () async => payload = await showAgentEditDialog(context, existing: settingsCustom),
            child: const Text('open'),
          ),
        ),
      ),
    ));
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    expect(find.text('id'), findsOneWidget);
    expect(find.text('类型'), findsOneWidget);
    final idField = tester.widget<TextFormField>(find.byType(TextFormField).at(0));
    expect(idField.controller?.text, 'mine');
    expect(idField.enabled, isFalse);
    await tester.tap(find.text('保存'));
    await tester.pumpAndSettle();
    expect(payload, {'id': 'mine', 'label': 'Mine', 'command': 'mine', 'args': ['acp']});
  });

  testWidgets('胶囊显示 Agent 默认值，对话自身配置优先', (tester) async {
    final agent = settingsCatalog[0];
    const plain = ConversationRecord(id: 'c', workspaceId: 'w', agentId: 'claude-code', kind: 'claude-code', title: '', createdAt: '', updatedAt: '', status: ConversationStatus.idle);
    const pinned = ConversationRecord(id: 'c', workspaceId: 'w', agentId: 'claude-code', kind: 'claude-code', title: '', createdAt: '', updatedAt: '', status: ConversationStatus.idle, model: 'opus', permissionMode: 'plan');
    expect(effectiveModel(plain, agent), 'sonnet');
    expect(effectivePermissionMode(plain, agent), 'bypassPermissions');
    expect(effectiveModel(pinned, agent), 'opus');
    expect(effectivePermissionMode(pinned, agent), 'plan');
    // CLI 实际报告模型优先于对话配置，显示短名（去 vendor 前缀与日期后缀）
    const resolved = ConversationRecord(
      id: 'c',
      workspaceId: 'w',
      agentId: 'claude-code',
      kind: 'claude-code',
      title: '',
      createdAt: '',
      updatedAt: '',
      status: ConversationStatus.idle,
      model: 'sonnet',
      resolvedModel: 'anthropic/claude-opus-4-7-20260101',
    );
    expect(effectiveModel(resolved, agent), 'claude-opus-4-7');
    const aliasOnly = ConversationRecord(id: 'c', workspaceId: 'w', agentId: 'claude-code', kind: 'claude-code', title: '', createdAt: '', updatedAt: '', status: ConversationStatus.idle, model: 'default');
    expect(effectiveModel(aliasOnly, agent), 'sonnet');
    const bare = ConversationRecord(id: 'c', workspaceId: 'w', agentId: 'claude-code', kind: 'claude-code', title: '', createdAt: '', updatedAt: '', status: ConversationStatus.idle);
    expect(effectiveModel(bare, null), '默认模型');
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: PermissionCapsule(conversation: plain, agent: agent, running: false, onMode: (_) {}),
      ),
    ));
    expect(find.text('bypassPermissions'), findsOneWidget);
  });

  testWidgets('未安装的可装条目行尾「安装」：点击即装，运行中换成进度 spinner，完成后目录翻为可用', (tester) async {
    final app = FakeSettingsApp(settingsCodexInstallable);
    final installs = FakeSettingsInstalls(app);
    await tester.pumpWidget(settingsHost(const AgentConfigSection(), AgentDirectory(agents: const [settingsCodex], userIds: [], builtinIds: ['codex']), app: app, installs: installs));
    await tester.pumpAndSettle();
    expect(find.text('安装'), findsOneWidget);

    await tester.tap(find.text('安装'));
    // 运行中 spinner 常驻动画，不能 pumpAndSettle
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(installs.calls, ['codex']);
    expect(find.text('开始安装「Codex」…'), findsOneWidget);
    expect(find.text('安装'), findsNothing);
    expect(find.byType(CircularProgressIndicator), findsOneWidget);
    expect(find.byTooltip('npm install @openai/codex@0.180.0'), findsOneWidget);

    installs.pending.complete();
    // 完成提示直接顶掉「开始安装」那条，不必等前者超时
    await tester.pump();
    await tester.pumpAndSettle();
    expect(find.text('「Codex」安装完成，可以直接使用了'), findsOneWidget);
    expect(find.text('开始安装「Codex」…'), findsNothing);
    expect(find.byType(CircularProgressIndicator), findsNothing);
    expect(find.text('安装'), findsNothing);
  });

  testWidgets('安装失败：行尾红色图标可点开日志，关闭即清除', (tester) async {
    final app = FakeSettingsApp(settingsCodexInstallable);
    final installs = FakeSettingsInstalls(
      app,
      initial: const {'codex': AgentInstallProgress(running: false, stage: 'failed', lines: ['npm ERR! code E404', 'npm ERR! 404 Not Found'], error: 'npm 安装失败（E404）')},
    );
    await tester.pumpWidget(settingsHost(const AgentConfigSection(), AgentDirectory(agents: const [settingsCodex], userIds: [], builtinIds: ['codex']), app: app, installs: installs));
    await tester.pumpAndSettle();
    // 失败态不挡「安装」重试入口
    expect(find.text('安装'), findsOneWidget);
    expect(find.byTooltip('安装日志'), findsOneWidget);

    await tester.tap(find.byTooltip('安装日志'));
    await tester.pumpAndSettle();
    expect(find.text('「Codex」安装日志'), findsOneWidget);
    expect(find.textContaining('E404'), findsOneWidget);
    await tester.tap(find.text('关闭'));
    await tester.pumpAndSettle();
    expect(find.byTooltip('安装日志'), findsNothing);
  });
}
