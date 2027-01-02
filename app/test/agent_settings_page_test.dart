import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:fleet/client/dto.dart';
import 'package:fleet/ui/agents/settings/agent_settings_page.dart';

import 'agent_settings_fixture.dart';

void main() {
  testWidgets('Agent 设置页：hero 状态/版本/来源，新对话默认值行，CLI 与路径，配置行与编辑入口', (tester) async {
    agentSettingsTallViewport(tester);
    await tester.pumpWidget(agentSettingsHost('claude-code', agentSettingsDirectory()));
    await tester.pumpAndSettle();
    expect(find.text('Claude Code'), findsNWidgets(2));
    expect(find.text('可用 · 2.1.123 · Homebrew'), findsOneWidget);
    expect(find.text('使用中'), findsNothing);
    expect(find.text('新对话默认值'), findsOneWidget);
    expect(find.text('模型'), findsOneWidget);
    expect(find.text('sonnet'), findsOneWidget);
    expect(find.text('思考深度'), findsOneWidget);
    expect(find.text('高'), findsOneWidget);
    expect(find.text('权限模式'), findsOneWidget);
    expect(find.text('plan'), findsOneWidget);
    expect(find.text('只对之后新开的对话生效；「默认」就是用 Claude Code 自己的设置，已有对话可在头部胶囊单独覆盖'), findsOneWidget);
    expect(find.text('版本'), findsOneWidget);
    expect(find.text('2.1.123'), findsOneWidget);
    expect(find.text('程序路径'), findsOneWidget);
    expect(find.text('/opt/homebrew/bin/claude'), findsOneWidget);
    expect(find.text('Homebrew'), findsOneWidget);
    expect(find.byTooltip('复制路径'), findsOneWidget);
    expect(find.text('自定义 CLI 路径'), findsOneWidget);
    expect(find.text('自动检测'), findsOneWidget);
    expect(find.text('类型'), findsOneWidget);
    expect(find.text('ID'), findsNothing);
    expect(find.text('启动参数'), findsOneWidget);
    expect(find.text('--print'), findsOneWidget);
    expect(find.text('编辑配置'), findsOneWidget);
    expect(find.text('恢复默认'), findsNothing);
    expect(find.text('删除 Agent'), findsNothing);

    await tester.tap(find.text('编辑配置'));
    await tester.pumpAndSettle();
    expect(find.text('编辑 Agent'), findsOneWidget);
    await tester.tap(find.text('取消'));
    await tester.pumpAndSettle();
    expect(find.text('编辑 Agent'), findsNothing);
  });

  testWidgets('默认值行：模型/思考深度/权限模式选择后保存对应默认，选「默认」清除', (tester) async {
    final dir = FakeAgentSettingsDirectory(agentSettingsDirectory());
    await tester.pumpWidget(
      agentSettingsScope(
        dir: dir,
        child: const MaterialApp(home: AgentSettingsPage(agentId: 'claude-code')),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('模型'));
    await tester.pumpAndSettle();
    expect(find.text('默认'), findsOneWidget);
    await tester.tap(find.text('opus'));
    await tester.pumpAndSettle();

    await tester.tap(find.text('模型'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('默认'));
    await tester.pumpAndSettle();

    await tester.tap(find.text('思考深度'));
    await tester.pumpAndSettle();
    final track = tester.getRect(find.byKey(const ValueKey('effort-slider')));
    // 档位 [默认, 低, 中, 高, 最高]，点第 1 档（低）
    await tester.tapAt(Offset(track.left + 13 + 0.25 * (track.width - 26), track.center.dy));
    await tester.pumpAndSettle();

    await tester.tap(find.text('权限模式'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('default'));
    await tester.pumpAndSettle();

    const base = {
      'id': 'claude-code',
      'label': 'Claude Code',
      'command': 'claude',
      'args': ['--print'],
    };
    expect(dir.saved, [
      {...base, 'defaultPermissionMode': 'plan', 'defaultModel': 'opus', 'defaultEffort': 'high'},
      {...base, 'defaultPermissionMode': 'plan', 'defaultEffort': 'high'},
      {...base, 'defaultPermissionMode': 'plan', 'defaultModel': 'sonnet', 'defaultEffort': 'low'},
      {...base, 'defaultPermissionMode': 'default', 'defaultModel': 'sonnet', 'defaultEffort': 'high'},
    ]);
  });

  testWidgets('用户管理的内置条目可恢复默认：确认后移除并返回上一页；自定义条目可删除', (tester) async {
    agentSettingsTallViewport(tester);
    final dir = FakeAgentSettingsDirectory(agentSettingsDirectory(userIds: ['claude-code']));
    await tester.pumpWidget(
      agentSettingsScope(
        dir: dir,
        child: MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (context) => TextButton(
                onPressed: () => Navigator.of(context).push(AgentSettingsPage.route('claude-code')),
                child: const Text('open'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('恢复默认'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('恢复默认'));
    await tester.pumpAndSettle();
    expect(find.text('恢复默认？'), findsOneWidget);
    expect(find.text('「Claude Code」将恢复为内置配置。'), findsOneWidget);
    await tester.tap(find.widgetWithText(FilledButton, '恢复默认'));
    await tester.pumpAndSettle();
    expect(dir.removed, ['claude-code']);
    expect(find.byType(AgentSettingsPage), findsNothing);
    expect(find.text('open'), findsOneWidget);

    final custom = FakeAgentSettingsDirectory(agentSettingsDirectory(userIds: ['mine']));
    await tester.pumpWidget(
      agentSettingsScope(
        dir: custom,
        child: const MaterialApp(home: AgentSettingsPage(agentId: 'mine')),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('新对话默认值'), findsNothing);
    await tester.tap(find.text('删除 Agent'));
    await tester.pumpAndSettle();
    expect(find.text('删除 Agent？'), findsOneWidget);
    await tester.tap(find.widgetWithText(FilledButton, '删除'));
    await tester.pumpAndSettle();
    expect(custom.removed, ['mine']);
  });

  testWidgets('未知 id 显示「Agent 不存在」；不可装的未安装条目提示去编辑配置', (tester) async {
    await tester.pumpWidget(agentSettingsHost('ghost', agentSettingsDirectory()));
    await tester.pumpAndSettle();
    expect(find.text('Agent 不存在'), findsOneWidget);

    final lonelyDir = AgentDirectory(agents: const [agentSettingsLonely], userIds: const [], builtinIds: const []);
    await tester.pumpWidget(
      agentSettingsScope(
        dir: FakeAgentSettingsDirectory(lonelyDir),
        app: FakeAgentSettingsApp(agentSettingsLonelyMissing),
        child: const MaterialApp(home: AgentSettingsPage(agentId: 'lonely')),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('未检测到 CLI'), findsOneWidget);
    expect(find.text('未检测到启动命令；请先安装 CLI，或在下方「自定义 CLI 路径」里指定可执行文件'), findsOneWidget);
    expect(find.text('安装'), findsNothing);
  });

  testWidgets('未安装可装条目：点装进入安装中，完成后状态翻为可用', (tester) async {
    final app = FakeAgentSettingsApp(agentSettingsCodexInstallable);
    final installs = FakeAgentSettingsInstalls(app);
    await tester.pumpWidget(
      agentSettingsHost(
        'codex',
        AgentDirectory(agents: const [agentSettingsCodex], userIds: const [], builtinIds: const ['codex']),
        app: app,
        installs: installs,
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('未检测到 CLI'), findsOneWidget);
    expect(find.text('安装'), findsOneWidget);

    await tester.tap(find.text('安装'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(installs.calls, ['codex']);
    expect(find.text('安装'), findsNothing);
    expect(find.text('安装中…'), findsOneWidget);
    expect(find.byType(CircularProgressIndicator), findsOneWidget);
    expect(find.text('开始安装「Codex」…'), findsOneWidget);

    installs.pending.complete();
    await tester.pump();
    await tester.pumpAndSettle();
    expect(find.text('可用'), findsOneWidget);
    expect(find.byType(CircularProgressIndicator), findsNothing);
    expect(find.text('「Codex」安装完成，可以直接使用了'), findsOneWidget);
  });

  testWidgets('自定义 CLI 路径：弹窗带当前命令，保存只改 command 其余默认值原样', (tester) async {
    agentSettingsTallViewport(tester);
    final dir = FakeAgentSettingsDirectory(agentSettingsDirectory());
    await tester.pumpWidget(
      agentSettingsScope(
        dir: dir,
        child: const MaterialApp(home: AgentSettingsPage(agentId: 'claude-code')),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('自定义 CLI 路径'));
    await tester.pumpAndSettle();
    expect(find.text('自定义 CLI 路径'), findsNWidgets(2));
    expect(find.text('claude'), findsOneWidget);

    await tester.enterText(find.byType(TextField), '/usr/local/bin/claude');
    await tester.pumpAndSettle();
    await tester.tap(find.text('保存'));
    await tester.pumpAndSettle();
    expect(dir.saved, [
      {
        'id': 'claude-code',
        'label': 'Claude Code',
        'command': '/usr/local/bin/claude',
        'args': ['--print'],
        'defaultPermissionMode': 'plan',
        'defaultModel': 'sonnet',
        'defaultEffort': 'high',
      },
    ]);
    expect(find.text('自定义 CLI 路径'), findsOneWidget);
  });

  testWidgets('id 与类型不同的条目（自定义 ACP 预设）在配置卡单独列出 ID 行', (tester) async {
    agentSettingsTallViewport(tester);
    final lonelyDir = AgentDirectory(agents: const [agentSettingsLonely], userIds: const [], builtinIds: const []);
    await tester.pumpWidget(
      agentSettingsScope(
        dir: FakeAgentSettingsDirectory(lonelyDir),
        app: FakeAgentSettingsApp(agentSettingsLonelyMissing),
        child: const MaterialApp(home: AgentSettingsPage(agentId: 'lonely')),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('类型'), findsOneWidget);
    expect(find.text('ID'), findsOneWidget);
    expect(find.text('lonely'), findsNWidgets(2));
  });

  testWidgets('该 Agent 有运行中的对话：hero 右侧显示「使用中」胶囊', (tester) async {
    const running = ConversationRecord(
      id: 'c1',
      workspaceId: 'w',
      agentId: 'claude-code',
      kind: 'claude-code',
      title: 't',
      createdAt: '2026-12-29T00:00:00Z',
      updatedAt: '2026-12-29T00:00:00Z',
      status: ConversationStatus.running,
    );
    final app = FakeAgentSettingsApp(agentSettingsCatalog, const [running]);
    await tester.pumpWidget(agentSettingsHost('claude-code', agentSettingsDirectory(), app: app));
    await tester.pumpAndSettle();
    expect(find.text('使用中'), findsOneWidget);
    expect(find.byTooltip('该 Agent 有正在运行的对话'), findsOneWidget);
  });
}
