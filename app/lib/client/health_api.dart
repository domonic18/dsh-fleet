import 'api.dart';

/// 服务端版本信息（/api/healthz）：应用版本与提交号
class AppInfo {
  const AppInfo({required this.version, this.commit});

  final String version;
  final String? commit;

  String get label => commit == null ? version : '$version · $commit';
}

Future<AppInfo> fetchAppInfo() async {
  final map = await getJson('/api/healthz');
  return AppInfo(version: map['version'] as String? ?? '', commit: map['commit'] as String?);
}
