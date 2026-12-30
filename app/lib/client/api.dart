// 按平台选实现：Web 走 fetch，VM（flutter test）只有抛错桩；共用类型留在这里
export 'api_vm.dart' if (dart.library.js_interop) 'api_web.dart';

typedef JsonPost = Future<Map<String, dynamic>> Function(String path, Map<String, dynamic> body);

class ApiException implements Exception {
  const ApiException(this.status, this.message);

  final int status;
  final String message;

  @override
  String toString() => 'ApiException($status)：$message';
}
