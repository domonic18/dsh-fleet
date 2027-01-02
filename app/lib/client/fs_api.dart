// 机器人目录文件接口（/api/agents/fs/* 与 /api/agents/git/status）：路径限定由服务端校验
import 'api.dart';
import 'dto_file_tree.dart';

/// `fs/delete` 的撤销凭证：撤销窗内凭 token 原路恢复
typedef TrashTicket = ({String token, String path});

/// 文件接口归属（M5）：deviceId 非空 = 远端设备；local = 本机（即使远端有同路径机器人也不走服务端路径映射）。
/// 默认值不附加任何字段，等同于没有远程设备时的旧行为
typedef FsScope = ({String? deviceId, bool local});

const FsScope noFsScope = (deviceId: null, local: false);

Map<String, dynamic> _scoped(Map<String, dynamic> body, FsScope scope) => {
  ...body,
  'deviceId': ?scope.deviceId,
  if (scope.local) 'localOnly': true,
};

/// 图片字节经 GET 路由按路径回取（Web 同源；原生桌面拼上本机服务基地址）
String fileUrl(String path, {FsScope scope = noFsScope}) => absoluteApiUrl(
  '/api/agents/fs/file?path=${Uri.encodeQueryComponent(path)}'
  '${scope.deviceId == null ? '' : '&deviceId=${Uri.encodeQueryComponent(scope.deviceId!)}'}'
  '${scope.local ? '&localOnly=1' : ''}',
);

// —— 读取 ——

Future<FileTreeListing> fetchFileTree(String path, {FsScope scope = noFsScope}) async =>
    FileTreeListing.fromJson(await postJson('/api/agents/fs/tree', _scoped({'path': path}, scope)));

/// 目录选择用的一级目录列表；空路径 = 主目录
Future<DirListing> fetchDirListing(String path, {FsScope scope = noFsScope}) async {
  final map = await postJson('/api/agents/fs/list', _scoped({if (path.isNotEmpty) 'path': path}, scope));
  return DirListing(
    path: map['path'] as String,
    parent: map['parent'] as String?,
    dirs: [
      for (final item in map['dirs'] as List) DirEntry(name: item['name'] as String, path: item['path'] as String),
    ],
  );
}

/// 按文件名子串递归找文件（服务端跳过 node_modules / build 等目录）
Future<FileFindListing> fetchFileFind(String path, String query, {FsScope scope = noFsScope}) async =>
    FileFindListing.fromJson(await postJson('/api/agents/fs/find', _scoped({'path': path, 'query': query}, scope)));

Future<GitStatusDto> fetchGitStatus(String path, {FsScope scope = noFsScope}) async =>
    GitStatusDto.fromJson((await postJson('/api/agents/git/status', _scoped({'path': path}, scope)))['status']);

Future<FileContent> fetchFileContent(String path, {FsScope scope = noFsScope}) async {
  final raw = (await postJson('/api/agents/fs/read', _scoped({'path': path}, scope)))['file'];
  if (raw is! Map<String, dynamic>) throw const ApiException(0, '响应缺少文件内容');
  return FileContent.fromJson(raw);
}

// —— 变更 ——
// 变更动作经参数给定的 post 走：FileOps 靠它注入假服务端，生产传默认 postJson

Future<String> createEntry(
  JsonPost post, {
  required String parentPath,
  required String name,
  required bool dir,
  FsScope scope = noFsScope,
}) async {
  final parent = parentPath == '/' ? '' : parentPath;
  final map = await post(
    '/api/agents/fs/create',
    _scoped({'path': '$parent/$name', 'kind': dir ? 'dir' : 'file'}, scope),
  );
  return map['path'] as String;
}

Future<String> renameEntry(
  JsonPost post, {
  required String path,
  required String name,
  FsScope scope = noFsScope,
}) async => (await post('/api/agents/fs/rename', _scoped({'path': path, 'name': name}, scope)))['path'] as String;

Future<TrashTicket> deleteEntry(JsonPost post, String path, {FsScope scope = noFsScope}) async {
  final map = await post('/api/agents/fs/delete', _scoped({'path': path}, scope));
  return (token: map['token'] as String, path: map['path'] as String);
}

Future<void> restoreEntry(JsonPost post, String token, {FsScope scope = noFsScope}) =>
    post('/api/agents/fs/restore', _scoped({'token': token}, scope));
