import 'dart:io';

import 'package:fleet/client/native_http_config.dart';
import 'package:fleet/desktop/desktop_app.dart';
import 'package:fleet/desktop/server_launcher.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

const _defaultOptions = DesktopServerOptions(
  nodePath: '/fake/node',
  serverBundlePath: '/fake/server.mjs',
  dataDir: '/fake/data',
  hostFilePath: '/fake/host.json',
);

const _home = Directionality(textDirection: TextDirection.ltr, child: Text('主工作台已就绪'));

class _FakeLauncher extends DesktopServerLauncher {
  _FakeLauncher({required this.fail}) : super(options: _defaultOptions);

  final bool fail;
  int startCalls = 0;
  int stopCalls = 0;

  @override
  Future<DesktopServerHandle> start({Duration readyTimeout = const Duration(seconds: 25)}) async {
    startCalls += 1;
    if (fail) throw Exception('node binary missing');
    return DesktopServerHandle(Uri.parse('http://127.0.0.1:43210/'), 'tok-fake', 12345, () async {
      stopCalls += 1;
    });
  }
}

Future<void> _flushUntil(WidgetTester tester, Finder target) async {
  for (var i = 0; i < 30 && target.evaluate().isEmpty; i++) {
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
    await tester.pump();
  }
}

void main() {
  tearDown(resetNativeHttp);

  testWidgets('DesktopRoot 就绪后配置原生 HTTP 并展示主界面，销毁时停服务端', (tester) async {
    late _FakeLauncher launcher;
    await tester.pumpWidget(
      DesktopRoot(
        serverOptions: _defaultOptions,
        prefsFilePath: '${Directory.systemTemp.path}/fleet-desktop-app-test-prefs.json',
        launcherFactory: (_) => launcher = _FakeLauncher(fail: false),
        home: _home,
      ),
    );
    expect(find.text('正在启动本机服务…'), findsOneWidget);
    await _flushUntil(tester, find.text('主工作台已就绪'));

    expect(find.text('主工作台已就绪'), findsOneWidget);
    expect(launcher.startCalls, 1);
    expect(nativeHttpConfig.baseUri, Uri.parse('http://127.0.0.1:43210/'));
    expect(nativeHttpConfig.token, 'tok-fake');

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();
    expect(launcher.stopCalls, 1);
  });

  testWidgets('启动失败显示错误与重试按钮，重试成功后进入主界面', (tester) async {
    var shouldFail = true;
    final launchers = <_FakeLauncher>[];
    await tester.pumpWidget(
      DesktopRoot(
        serverOptions: _defaultOptions,
        prefsFilePath: '${Directory.systemTemp.path}/fleet-desktop-app-test-prefs.json',
        launcherFactory: (_) {
          final created = _FakeLauncher(fail: shouldFail);
          launchers.add(created);
          return created;
        },
        home: _home,
      ),
    );
    await _flushUntil(tester, find.text('本机服务启动失败'));
    expect(find.text('本机服务启动失败'), findsOneWidget);
    expect(find.textContaining('node binary missing'), findsOneWidget);

    shouldFail = false;
    await tester.tap(find.text('重试'));
    await _flushUntil(tester, find.text('主工作台已就绪'));
    expect(launchers, hasLength(2));
    expect(launchers.last.startCalls, 1);
    expect(find.text('主工作台已就绪'), findsOneWidget);
  });
}
