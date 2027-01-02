import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:fleet/client/dto.dart';
import 'package:fleet/state/agent_install.dart';
import 'package:fleet/ui/settings/agent_config_section.dart';

import 'settings_fixture.dart';

void main() {
  testWidgets('未安装的可装条目行尾「安装」：点击即装，运行中换成进度 spinner，完成后目录翻为可用', (tester) async {
    final app = FakeSettingsApp(settingsCodexInstallable);
    final installs = FakeSettingsInstalls(app);
    await tester.pumpWidget(
      settingsHost(
        const AgentConfigSection(),
        AgentDirectory(agents: const [settingsCodex], userIds: [], builtinIds: ['codex']),
        app: app,
        installs: installs,
      ),
    );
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
      initial: const {
        'codex': AgentInstallProgress(
          running: false,
          stage: 'failed',
          lines: ['npm ERR! code E404', 'npm ERR! 404 Not Found'],
          error: 'npm 安装失败（E404）',
        ),
      },
    );
    await tester.pumpWidget(
      settingsHost(
        const AgentConfigSection(),
        AgentDirectory(agents: const [settingsCodex], userIds: [], builtinIds: ['codex']),
        app: app,
        installs: installs,
      ),
    );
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
