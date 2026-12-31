// 机器人目录文件接口（/api/agents/fs/* 与 /api/agents/git/status）：路径限定由服务端校验
import 'api.dart';
import 'dto_file_tree.dart';

/// `fs/delete` 的撤销凭证：撤销窗内凭 token 原路恢复
typedef TrashTicket = ({String token, String path});

/// 图片字节经 GET 路由按路径回取（同源）
String fileUrl(String path) => '/api/agents/fs/file?path=${Uri.encodeQueryComponent(path)}';

// —— 读取 ——

Future<FileTreeListing> fetchFileTree(String path) async => FileTreeListing.fromJson(await postJson('/api/agents/fs/tree', {'path': path}));

/// 目录选择用的一级目录列表；空路径 = 主目录
Future<DirListing> fetchDirListing(String path, {String? deviceId}) async {
  final map = await postJson('/api/agents/fs/list', {if (path.isNotEmpty) 'path': path, 'deviceId': ?deviceId});
  return DirListing(
    path: map['path'] as String,
    parent: map['parent'] as String?,
    dirs: [for (final item in map['dirs'] as List) DirEntry(name: item['name'] as String, path: item['path'] as String)],
  );
}

/// 按文件名子串递归找文件（服务端跳过 node_modules / build 等目录）
Future<FileFindListing> fetchFileFind(String path, String query) async =>
    FileFindListing.fromJson(await postJson('/api/agents/fs/find', {'path': path, 'query': query}));

Future<GitStatusDto> fetchGitStatus(String path) async =>
    GitStatusDto.fromJson((await postJson('/api/agents/git/status', {'path': path}))['status']);

Future<FileContent> fetchFileContent(String path) async {
  final raw = (await postJson('/api/agents/fs/read', {'path': path}))['file'];
  if (raw is! Map<String, dynamic>) throw const ApiException(0, '响应缺少文件内容');
  return FileContent.fromJson(raw);
}

// —— 变更 ——
// 变更动作经参数给定的 post 走：FileOps 靠它注入假服务端，生产传默认 postJson

Future<String> createEntry(JsonPost post, {required String parentPath, required String name, required bool dir}) async {
  final parent = parentPath == '/' ? '' : parentPath;
  final map = await post('/api/agents/fs/create', {'path': '$parent/$name', 'kind': dir ? 'dir' : 'file'});
  return map['path'] as String;
}

Future<String> renameEntry(JsonPost post, {required String path, required String name}) async =>
    (await post('/api/agents/fs/rename', {'path': path, 'name': name}))['path'] as String;

Future<TrashTicket> deleteEntry(JsonPost post, String path) async {
  final map = await post('/api/agents/fs/delete', {'path': path});
  return (token: map['token'] as String, path: map['path'] as String);
}

Future<void> restoreEntry(JsonPost post, String token) => post('/api/agents/fs/restore', {'token': token});
