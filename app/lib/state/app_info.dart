import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../client/health_api.dart';

// 关于页的应用版本（服务端 package.json 的版本 + 提交号）
final appInfoProvider = FutureProvider.autoDispose<AppInfo>((ref) => fetchAppInfo());
