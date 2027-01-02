import 'dart:async';
import 'dart:convert';
import 'dart:io';

// macOS 从 Finder 启动时 PATH 常只有系统目录：login shell 探测一次，再按 M5 远端 runner 规则把常见目录补在末尾（不覆盖已有项）
String mergePathWithFallbacks(String basePath, {required String home, String? bundledNodeBinDir}) {
  final entries = basePath.split(':').where((e) => e.trim().isNotEmpty).toList();
  final tail = ['/opt/homebrew/bin', '/usr/local/bin', '$home/.local/bin', '$home/.volta/bin', ?bundledNodeBinDir];
  for (final dir in tail) {
    if (!entries.contains(dir)) entries.add(dir);
  }
  return entries.join(':');
}

String? parseMarkedPath(String output) {
  final match = RegExp('__FLEET_PATH_START__\\s*\\n([^\\n]*)\\n__FLEET_PATH_END__').firstMatch(output);
  final value = match?.group(1)?.trim();
  return value == null || value.isEmpty ? null : value;
}

Future<String?> probeLoginShellPath({Duration timeout = const Duration(seconds: 5)}) async {
  final shell = Platform.environment['SHELL'] ?? '/bin/zsh';
  try {
    final result = await Process.run(shell, [
      '-ilc',
      'printf "__FLEET_PATH_START__\\n%s\\n__FLEET_PATH_END__\\n" "\$PATH"',
    ]).timeout(timeout);
    if (result.exitCode != 0) return null;
    return parseMarkedPath(result.stdout.toString());
  } on ProcessException {
    return null;
  } on TimeoutException {
    return null;
  }
}

class DesktopServerOptions {
  const DesktopServerOptions({
    required this.nodePath,
    required this.serverBundlePath,
    required this.dataDir,
    required this.hostFilePath,
    this.staticDir,
    this.pathOverride,
    this.extraEnv = const {},
  });

  final String nodePath;
  final String serverBundlePath;
  final String dataDir;
  final String hostFilePath;
  final String? staticDir;
  final String? pathOverride;
  final Map<String, String> extraEnv;
}

class DesktopServerHandle {
  DesktopServerHandle(this.baseUri, this.token, this.processId, this._onStop);

  final Uri baseUri;
  final String token;
  final int processId;
  final Future<void> Function() _onStop;
  bool _stopped = false;

  Future<void> stop() {
    if (_stopped) return Future.value();
    _stopped = true;
    return _onStop();
  }
}

// 拉起内嵌 Node 跑单文件服务端：stdout/stderr 必须持续排空（管道写满会卡死子进程），只留尾部日志供报错诊断
class DesktopServerLauncher {
  DesktopServerLauncher({required this.options});

  final DesktopServerOptions options;

  bool _childExited = false;

  Future<DesktopServerHandle> start({Duration readyTimeout = const Duration(seconds: 25)}) async {
    await Directory(options.dataDir).create(recursive: true);
    final home = Platform.environment['HOME'] ?? '';
    final shellPath = options.pathOverride != null ? null : await probeLoginShellPath();
    final basePath = options.pathOverride ?? shellPath ?? Platform.environment['PATH'] ?? '/usr/bin:/bin';
    final path = mergePathWithFallbacks(basePath, home: home, bundledNodeBinDir: File(options.nodePath).parent.path);

    final env = <String, String>{
      ...Platform.environment,
      ...options.extraEnv,
      'PATH': path,
      'PORT': '0',
      'FLEET_DESKTOP': '1',
      'FLEET_DATA_DIR': options.dataDir,
      'FLEET_HOST_FILE': options.hostFilePath,
      'FLEET_PARENT_PID': pid.toString(),
      if (options.staticDir != null) 'FLEET_STATIC_DIR': options.staticDir!,
    };
    final child = await Process.start(
      options.nodePath,
      [options.serverBundlePath],
      workingDirectory: options.dataDir,
      environment: env,
    );
    _childExited = false;
    unawaited(child.exitCode.then((_) => _childExited = true));
    final logBuffer = StringBuffer();
    child.stdout.transform(utf8.decoder).listen((chunk) => _appendLog(logBuffer, chunk), onError: (_) {});
    child.stderr.transform(utf8.decoder).listen((chunk) => _appendLog(logBuffer, chunk), onError: (_) {});

    try {
      final record = await _awaitOwnHostFile(child, readyTimeout, logBuffer);
      final port = record['port'] as int;
      final token = record['token'] as String;
      return DesktopServerHandle(Uri.parse('http://127.0.0.1:$port/'), token, child.pid, () => _stopChild(child));
    } catch (error) {
      await _killUnresponsive(child);
      rethrow;
    }
  }

  Future<Map<String, dynamic>> _awaitOwnHostFile(Process child, Duration timeout, StringBuffer logBuffer) async {
    final deadline = DateTime.now().add(timeout);
    while (DateTime.now().isBefore(deadline)) {
      if (_childExited) {
        throw StateError('桌面服务端启动即退出（code=${child.exitCode}）：${_tail(logBuffer)}');
      }
      try {
        final file = File(options.hostFilePath);
        if (await file.exists()) {
          final decoded = jsonDecode(await file.readAsString());
          if (decoded is Map<String, dynamic> &&
              decoded['pid'] == child.pid &&
              decoded['token'] is String &&
              decoded['port'] is int) {
            return decoded;
          }
        }
      } on FormatException {
        // 原子写入下一般不会遇到半截文件；遇到即下一轮重读
      } on FileSystemException {
        // 文件尚未落盘
      }
      await Future<void>.delayed(const Duration(milliseconds: 150));
    }
    throw TimeoutException('桌面服务端未在 ${timeout.inSeconds}s 内就绪：${_tail(logBuffer)}', timeout);
  }

  Future<void> _stopChild(Process child) async {
    if (_childExited) return;
    child.kill(ProcessSignal.sigterm);
    final exited = await _waitExit(child, const Duration(seconds: 10));
    if (!exited) await _killUnresponsive(child);
  }

  Future<bool> _waitExit(Process child, Duration timeout) async {
    final deadline = DateTime.now().add(timeout);
    while (!_childExited && DateTime.now().isBefore(deadline)) {
      await Future<void>.delayed(const Duration(milliseconds: 100));
    }
    return _childExited;
  }

  Future<void> _killUnresponsive(Process child) async {
    if (_childExited) return;
    child.kill(ProcessSignal.sigkill);
    await _waitExit(child, const Duration(seconds: 5));
  }

  void _appendLog(StringBuffer buffer, String chunk) {
    buffer.write(chunk);
    if (buffer.length > 8192) {
      final text = buffer.toString();
      buffer
        ..clear()
        ..write(text.substring(text.length - 4096));
    }
  }

  String _tail(StringBuffer buffer) => buffer.toString().trim();
}
