import 'package:material_ui/material_ui.dart';

import '../client/native_http_config.dart';
import '../client/prefs_vm.dart';
import '../main.dart' show FleetApp;
import 'server_launcher.dart';

// 桌面原生启动根组件：拉内置 Node 服务端 → 注入 token/基地址 → 进入与 Web 共用的 FleetApp
class DesktopRoot extends StatefulWidget {
  const DesktopRoot({
    required this.serverOptions,
    required this.prefsFilePath,
    this.launcherFactory,
    this.home = const FleetApp(),
    super.key,
  });

  final DesktopServerOptions serverOptions;
  final String prefsFilePath;
  final DesktopServerLauncher Function(DesktopServerOptions options)? launcherFactory;
  final Widget home;

  @override
  State<DesktopRoot> createState() => _DesktopRootState();
}

class _DesktopRootState extends State<DesktopRoot> with WidgetsBindingObserver {
  DesktopServerHandle? _handle;
  Object? _error;
  bool _starting = false;
  int _attempt = 0;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _boot();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    resetNativeHttp();
    final handle = _handle;
    _handle = null;
    if (handle != null) handle.stop();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.detached) {
      _handle?.stop();
    }
  }

  Future<void> _boot() async {
    final attempt = ++_attempt;
    setState(() {
      _starting = true;
      _error = null;
    });
    try {
      final launcher =
          widget.launcherFactory?.call(widget.serverOptions) ?? DesktopServerLauncher(options: widget.serverOptions);
      final handle = await launcher.start();
      if (!mounted || attempt != _attempt) {
        await handle.stop();
        return;
      }
      await initNativePrefs(widget.prefsFilePath);
      configureNativeHttp(baseUri: handle.baseUri, token: handle.token);
      if (!mounted || attempt != _attempt) return;
      setState(() {
        _handle = handle;
        _starting = false;
      });
    } catch (error) {
      if (!mounted || attempt != _attempt) return;
      setState(() {
        _error = error;
        _starting = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_handle != null && !_starting && _error == null) return widget.home;
    return MaterialApp(
      title: 'dsh-fleet',
      themeMode: ThemeMode.dark,
      home: Scaffold(
        body: Center(
          child: Padding(
            padding: const EdgeInsets.all(32),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 560),
              child: _error != null ? _errorView(_error!) : _startingView(),
            ),
          ),
        ),
      ),
    );
  }

  Widget _startingView() => const Column(
    mainAxisSize: MainAxisSize.min,
    children: [CircularProgressIndicator(), SizedBox(height: 20), Text('正在启动本机服务…')],
  );

  Widget _errorView(Object error) => Column(
    mainAxisSize: MainAxisSize.min,
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      const Text('本机服务启动失败', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w600)),
      const SizedBox(height: 12),
      SelectableText('$error'),
      const SizedBox(height: 20),
      FilledButton(onPressed: _boot, child: const Text('重试')),
    ],
  );
}
