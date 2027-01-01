import 'dart:io';

// 原生端共享的 HTTP 连接配置：桌面启动器在拉起本机服务后调用 configureNativeHttp 注入；
// 单测默认不配置（baseUri == null），api_vm / sse_vm 维持抛 UnsupportedError 的隔离保护
class NativeHttpConfig {
  Uri? baseUri;
  String? token;
  HttpClient Function()? clientFactory;

  HttpClient newClient() {
    final client = clientFactory?.call() ?? HttpClient();
    // 回环连接必须直连，不能被 macOS 系统代理软件截走
    client.findProxy = (uri) => 'DIRECT';
    client.connectionTimeout = const Duration(seconds: 15);
    return client;
  }
}

final nativeHttpConfig = NativeHttpConfig();

void configureNativeHttp({required Uri baseUri, String? token, HttpClient Function()? clientFactory}) {
  nativeHttpConfig.baseUri = baseUri;
  nativeHttpConfig.token = token;
  nativeHttpConfig.clientFactory = clientFactory;
}

void resetNativeHttp() {
  nativeHttpConfig.baseUri = null;
  nativeHttpConfig.token = null;
  nativeHttpConfig.clientFactory = null;
}

Uri resolveNativeUri(String path) {
  final parsed = Uri.parse(path);
  if (parsed.hasScheme) return parsed;
  final base = nativeHttpConfig.baseUri;
  if (base == null) throw UnsupportedError('原生 HTTP 尚未配置基地址（桌面壳需在启动服务后调用 configureNativeHttp）');
  return base.resolve(path);
}

Map<String, String>? nativeTokenHeaders() {
  final token = nativeHttpConfig.token;
  return token == null || token.isEmpty ? null : {'x-fleet-token': token};
}
