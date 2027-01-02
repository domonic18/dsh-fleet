import 'dart:io';

import 'server_launcher.dart';

class DesktopPaths {
  const DesktopPaths({required this.serverOptions, required this.prefsFilePath, required this.dataRoot});

  final DesktopServerOptions serverOptions;
  final String prefsFilePath;
  final String dataRoot;
}

// 路径约定与 macOS Runner 打包一致：<App>/Contents/Resources/{node/bin/node, server/fleet-server.mjs, web}
// 开发或测试可用 FLEET_DESKTOP_NODE / FLEET_DESKTOP_SERVER_BUNDLE / FLEET_DESKTOP_DATA_DIR 覆盖
DesktopPaths resolveDesktopPaths({Map<String, String>? env, String? executablePath}) {
  final e = env ?? Platform.environment;
  final exe = executablePath ?? Platform.resolvedExecutable;
  final exeDir = File(exe).parent;
  String? resourcesDir;
  if (exeDir.path.split(Platform.pathSeparator).last == 'MacOS') {
    final contents = exeDir.parent;
    resourcesDir = '${contents.path}/Resources';
  }

  final home = e['HOME'] ?? '';
  final dataRoot =
      e['FLEET_DESKTOP_DATA_DIR'] ??
      (home.isEmpty ? Directory.systemTemp.path : '$home/Library/Application Support/dsh-fleet');
  final nodePath = e['FLEET_DESKTOP_NODE'] ?? (resourcesDir == null ? 'node' : '$resourcesDir/node/bin/node');
  final bundlePath =
      e['FLEET_DESKTOP_SERVER_BUNDLE'] ??
      (resourcesDir == null ? 'fleet-server.mjs' : '$resourcesDir/server/fleet-server.mjs');
  final webDir = resourcesDir == null ? null : '$resourcesDir/web';

  return DesktopPaths(
    dataRoot: dataRoot,
    prefsFilePath: '$dataRoot/desktop-prefs.json',
    serverOptions: DesktopServerOptions(
      nodePath: nodePath,
      serverBundlePath: bundlePath,
      dataDir: '$dataRoot/agents',
      hostFilePath: '$dataRoot/host.json',
      staticDir: webDir != null && Directory(webDir).existsSync() ? webDir : null,
    ),
  );
}
