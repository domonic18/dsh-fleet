import 'dart:convert';
import 'dart:io';

import 'package:fleet/desktop/desktop_env.dart';
import 'package:fleet/desktop/server_launcher.dart';
import 'package:flutter_test/flutter_test.dart';

String? findNode() {
  for (final candidate in ['/opt/homebrew/bin/node', '/usr/local/bin/node', '/usr/bin/node']) {
    if (File(candidate).existsSync()) return candidate;
  }
  final lookup = Process.runSync('which', ['node']);
  if (lookup.exitCode == 0) {
    final p = (lookup.stdout as String).trim();
    if (p.isNotEmpty && File(p).existsSync()) return p;
  }
  return null;
}

void main() {
  group('PATH 工具函数', () {
    test('mergePathWithFallbacks 不覆盖已有项并把缺失目录补在末尾，内置 node bin 放在最末位兜底', () {
      final merged = mergePathWithFallbacks(
        '/usr/bin:/opt/homebrew/bin',
        home: '/home/x',
        bundledNodeBinDir: '/App/Contents/Resources/node/bin',
      ).split(':');
      expect(merged.take(2), ['/usr/bin', '/opt/homebrew/bin']);
      expect(merged.where((e) => e == '/opt/homebrew/bin'), hasLength(1));
      expect(merged, contains('/usr/local/bin'));
      expect(merged, contains('/home/x/.local/bin'));
      expect(merged.last, '/App/Contents/Resources/node/bin');

      final withoutBundle = mergePathWithFallbacks('/usr/bin', home: '/home/x');
      expect(withoutBundle.endsWith('/.volta/bin'), isTrue);
    });

    test('parseMarkedPath 从带噪声输出中提取标记行', () {
      expect(parseMarkedPath('noise\n__FLEET_PATH_START__\n/a:/b\n__FLEET_PATH_END__\nrest'), '/a:/b');
      expect(parseMarkedPath('no markers'), isNull);
      expect(parseMarkedPath('__FLEET_PATH_START__\n\n__FLEET_PATH_END__'), isNull);
    });
  });

  group('resolveDesktopPaths', () {
    test('从 Contents/MacOS 可执行路径推导 Resources 内置 node 与服务端 bundle', () {
      final paths = resolveDesktopPaths(
        env: const {'HOME': '/Users/tester'},
        executablePath: '/Applications/dsh-fleet.app/Contents/MacOS/dsh-fleet',
      );
      expect(paths.serverOptions.nodePath, '/Applications/dsh-fleet.app/Contents/Resources/node/bin/node');
      expect(
        paths.serverOptions.serverBundlePath,
        '/Applications/dsh-fleet.app/Contents/Resources/server/fleet-server.mjs',
      );
      expect(paths.dataRoot, '/Users/tester/Library/Application Support/dsh-fleet');
      expect(paths.serverOptions.staticDir, isNull);
    });

    test('非 bundle 路径回退到 PATH 中的 node 与 fleet-server.mjs', () {
      final paths = resolveDesktopPaths(env: const {'HOME': '/Users/tester'}, executablePath: '/tmp/flutter_tester');
      expect(paths.serverOptions.nodePath, 'node');
      expect(paths.serverOptions.serverBundlePath, 'fleet-server.mjs');
    });
  });

  group('DesktopServerLauncher（真实 spawn node）', () {
    final nodePath = findNode();
    late Directory dir;

    setUp(() async {
      dir = await Directory.systemTemp.createTemp('fleet-launcher-test-');
    });

    tearDown(() async {
      if (await dir.exists()) await dir.delete(recursive: true);
    });

    test('忽略旧 pid 残留 host.json，就绪后返回 baseUri/token，stop 触发 SIGTERM 收尾', () async {
      if (nodePath == null) return;
      final hostFile = '${dir.path}/host.json';
      await File(hostFile).writeAsString(jsonEncode({'pid': 999999, 'port': 1, 'token': 'stale'}));

      final script = File('${dir.path}/fake-server.cjs');
      await script.writeAsString('''
const fs = require('fs');
const file = process.env.FLEET_HOST_FILE;
const cleanup = () => { try { fs.unlinkSync(file); } catch (_) {} process.exit(0); };
process.on('SIGTERM', cleanup);
fs.writeFileSync(file, JSON.stringify({ version: 1, pid: process.pid, port: 43219, token: 'tok-' + process.pid, startedAt: Date.now(), parentPid: process.env.FLEET_PARENT_PID }));
setInterval(() => {}, 1000);
''');

      final launcher = DesktopServerLauncher(
        options: DesktopServerOptions(
          nodePath: nodePath,
          serverBundlePath: script.path,
          dataDir: '${dir.path}/data',
          hostFilePath: hostFile,
        ),
      );
      final handle = await launcher.start(readyTimeout: const Duration(seconds: 10));
      expect(handle.token, 'tok-${handle.processId}');
      expect(handle.baseUri.toString(), 'http://127.0.0.1:43219/');
      expect(await File(hostFile).exists(), isTrue);
      final record = jsonDecode(await File(hostFile).readAsString()) as Map<String, dynamic>;
      expect(record['parentPid'], '$pid');

      await handle.stop();
      await handle.stop();
      expect(await File(hostFile).exists(), isFalse);
      expect(Process.runSync('kill', ['-0', '${handle.processId}']).exitCode, isNot(0));
    });

    test('子进程不写 host.json 超时后被清理并报错', () async {
      if (nodePath == null) return;
      final script = File('${dir.path}/hang.cjs')..writeAsStringSync('setInterval(() => {}, 1000);');
      final launcher = DesktopServerLauncher(
        options: DesktopServerOptions(
          nodePath: nodePath,
          serverBundlePath: script.path,
          dataDir: '${dir.path}/data',
          hostFilePath: '${dir.path}/missing-host.json',
        ),
      );
      await expectLater(launcher.start(readyTimeout: const Duration(milliseconds: 800)), throwsA(anything));
    });
  });
}
