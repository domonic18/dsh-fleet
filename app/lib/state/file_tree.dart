import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../client/dto.dart';
import '../client/dto_file_tree.dart';
import '../client/fs_api.dart';
import 'app_state.dart';
import 'devices_state.dart';
import 'session_selection.dart';

/// 当前选中会话 / 机器人所属设备的文件归属：有远程设备时显式声明，避免服务端按路径映射把本机路径
/// 误判给同路径的远端机器人（本机与远端同路径只会在「远端就是本机」这种拓扑下出现）
final fsScopeProvider = Provider<FsScope>((ref) {
  if (ref.watch(devicesProvider.select((state) => state.devices.isEmpty))) return noFsScope;
  final workspace = ref
      .watch(appStateProvider)
      .value
      ?.workspaces
      .byId(ref.watch(effectiveSelectionProvider).workspaceId);
  if (workspace == null) return noFsScope;
  return (deviceId: workspace.deviceId, local: workspace.deviceId == null);
});

// 展开目录每进一级换一个 path 重新 watch
final fileTreeProvider = FutureProvider.autoDispose.family<FileTreeListing, String>(
  (ref, path) => fetchFileTree(path, scope: ref.watch(fsScopeProvider)),
);

// 目录选择弹窗用：空路径 = home；每进一级换一个 path 重新 watch
/// 目录选择查询：deviceId 非空 = 走远端设备的 fs/list（M5，服务端聚合代理按 deviceId 转发）
typedef FsListQuery = ({String path, String? deviceId});

final fsListProvider = FutureProvider.autoDispose.family<DirListing, FsListQuery>((ref, query) {
  final hasRemote = ref.watch(devicesProvider.select((state) => state.devices.isNotEmpty));
  // 选目录弹窗：远程设备显式归属；本机弹窗在有远程设备时声明 localOnly（远端可能同路径）
  final scope = query.deviceId != null
      ? (deviceId: query.deviceId, local: false)
      : hasRemote
      ? (deviceId: null, local: true)
      : noFsScope;
  return fetchDirListing(query.path, scope: scope);
});

// 过滤定位：按 (root, 查询词) 找文件；查询词由界面防抖后再传进来
final fileFindProvider = FutureProvider.autoDispose.family<FileFindListing, (String, String)>(
  (ref, args) => fetchFileFind(args.$1, args.$2, scope: ref.watch(fsScopeProvider)),
);

// git 状态与目录列表分开取：展开目录不重跑 git
final gitStatusProvider = FutureProvider.autoDispose.family<GitStatusDto, String>(
  (ref, path) => fetchGitStatus(path, scope: ref.watch(fsScopeProvider)),
);

/// 展开目录的读取状态：listing 与 error 同空 = 加载中
class FileTreeDirState {
  const FileTreeDirState.loading() : listing = null, error = null;
  const FileTreeDirState.ready(this.listing) : error = null;
  const FileTreeDirState.failed(this.error) : listing = null;

  final FileTreeListing? listing;
  final String? error;
}

enum FileTreeMessageKind { loading, failed, truncated, empty }

sealed class FileTreeLine {
  const FileTreeLine();

  int get depth;
}

class FileTreeEntryLine extends FileTreeLine {
  const FileTreeEntryLine({
    required this.entry,
    required this.depth,
    this.gitCode,
    this.absent = false,
    this.changed = false,
  });

  final FileTreeEntry entry;
  @override
  final int depth;
  final String? gitCode;
  // git 记为删除且磁盘上已不存在：合成行
  final bool absent;
  // 本会话 Agent 改过该文件 / 该目录下有本会话改动
  final bool changed;
}

class FileTreeMessageLine extends FileTreeLine {
  const FileTreeMessageLine({required this.kind, required this.depth, required this.path, this.message});

  final FileTreeMessageKind kind;
  @override
  final int depth;
  // 所属目录（重试 / 展开用）
  final String path;
  final String? message;
}

String _stripSlash(String path) => path.length > 1 && path.endsWith('/') ? path.substring(0, path.length - 1) : path;

enum FileTreeInputKind { file, folder, rename }

/// 树内行内输入（新建文件 / 新建文件夹 / 重命名）的位置与初值
class FileTreeInput {
  const FileTreeInput({required this.kind, required this.parentPath, required this.depth, this.path, this.text = ''});

  final FileTreeInputKind kind;
  // 新建的目标目录；重命名时是目标所在目录
  final String parentPath;
  final int depth;
  // 重命名的目标
  final String? path;
  final String text;

  FileTreeInput withText(String value) =>
      FileTreeInput(kind: kind, parentPath: parentPath, depth: depth, path: path, text: value);
}

String parentDir(String path) {
  final index = path.lastIndexOf('/');
  return index <= 0 ? '/' : path.substring(0, index);
}

bool _within(String path, String dir) => path == dir || path.startsWith(dir == '/' ? '/' : '$dir/');

String baseName(String path) => path.substring(path.lastIndexOf('/') + 1);

// 工具 diff 里的路径可能是相对工作区的写法，换成绝对路径
String resolveTreePath(String root, String path) =>
    path.startsWith('/') ? _stripSlash(path) : '${_stripSlash(root)}/$path';

/// path 在 root 之下时的相对路径；不在其下（或就是 root 本身）原样返回
String relativePathTo(String root, String path) {
  final rootDir = _stripSlash(root);
  if (!_within(path, rootDir) || path == rootDir) return path;
  return path.substring(rootDir == '/' ? 1 : rootDir.length + 1);
}

/// 以 dir 为基准解析 markdown 里的相对地址（去掉 #片段 与 ?查询，处理 . 与 ..）；
/// 绝对地址、带协议的（http:、data:）返回 null——外链图片一律不拉
String? resolveRelativePath(String dir, String relative) {
  final cleaned = relative.replaceAll(RegExp(r'[?#].*$'), '').trim();
  if (cleaned.isEmpty || cleaned.startsWith('/') || RegExp(r'^[A-Za-z][A-Za-z0-9+.-]*:').hasMatch(cleaned)) return null;
  final String decoded;
  try {
    decoded = Uri.decodeComponent(cleaned);
  } on ArgumentError {
    return null;
  }
  final parts = <String>[];
  for (final part in '${_stripSlash(dir)}/$decoded'.split('/')) {
    if (part.isEmpty || part == '.') continue;
    if (part == '..') {
      if (parts.isNotEmpty) parts.removeLast();
    } else {
      parts.add(part);
    }
  }
  return '/${parts.join('/')}';
}

const _nameMaxBytes = 255;
const _markdownExts = {'md', 'markdown'};

bool isMarkdownFile(String name) {
  final dot = name.lastIndexOf('.');
  return dot >= 0 && _markdownExts.contains(name.substring(dot + 1).toLowerCase());
}

/// 新建 / 重命名的名称校验，与服务端 workspace-files 的 validateName 同规则：返回问题描述，合法为 null
String? entryNameProblem(String name) {
  if (name.trim().isEmpty) return '名称不能为空';
  if (name == '.' || name == '..') return '名称不合法';
  if (name != name.trim()) return '名称首尾不能有空格';
  if (name.contains(RegExp(r'[/\\]')) || name.runes.any((rune) => rune < 0x20 || rune == 0x7f)) return '名称不能包含 / 或控制字符';
  if (utf8.encode(name).length > _nameMaxBytes) return '名称过长（最多 $_nameMaxBytes 字节）';
  return null;
}

/// root 之下、path 之上的各级目录（由近及远）；path 不在 root 下返回空
List<String> ancestorDirs(String root, String path) {
  final rootDir = _stripSlash(root);
  if (!_within(path, rootDir)) return const [];
  final dirs = <String>[];
  var current = parentDir(path);
  while (current.length > rootDir.length && current != '/') {
    dirs.add(current);
    current = parentDir(current);
  }
  return dirs;
}

int _rank(String code) => switch (code) {
  'U' => 0,
  'M' => 1,
  'D' => 2,
  'A' => 3,
  'R' => 4,
  '?' => 5,
  _ => 9,
};

/// git 条目按仓库根换成绝对路径，只留工作区内的；重命名原路径按删除计；目录继承子孙标记（冲突 > 修改 > 删除 > 新增 > 重命名 > 未跟踪）
({Map<String, String> codes, int changed}) gitCodesByPath(GitRepository git, String root) {
  final rootDir = _stripSlash(root);
  final gitDir = _stripSlash(git.root);
  final codes = <String, String>{};
  var changed = 0;
  void add(String path, String code) {
    codes[path] = code;
    changed += 1;
    for (final dir in ancestorDirs(rootDir, path)) {
      final current = codes[dir];
      if (current == null || _rank(code) < _rank(current)) codes[dir] = code;
    }
  }

  for (final entry in git.entries) {
    final from = entry.from;
    if (from != null) {
      final fromPath = '$gitDir/$from';
      if (_within(fromPath, rootDir)) add(fromPath, 'D');
    }
    final path = '$gitDir/${entry.path}';
    if (_within(path, rootDir)) add(path, entry.code);
  }
  return (codes: codes, changed: changed);
}

/// 工具栏的 git 提示：可读仓库报工作区内变更数，不可用给原因
String? gitHintLabel(GitStatusDto? git, {int changed = 0}) => switch (git) {
  null => null,
  GitRepository(:final truncated) => truncated ? '变更过多' : (changed == 0 ? null : '$changed 处变更'),
  GitUnavailable(:final reason) => switch (reason) {
    'not-repository' => '非 git 仓库',
    'git-unavailable' => '未检测到 git',
    'timeout' => 'git 状态超时',
    'too-large' => '变更过多',
    _ => 'git 状态不可用',
  },
};

/// 平铺虚拟树：只走进已展开的目录（未展开的目录不读取），目录先于文件、子目录紧跟其目录行；git 删除且磁盘缺失的文件合成 absent 行并入文件段
List<FileTreeLine> buildFileTreeLines({
  required String root,
  required Set<String> expanded,
  required FileTreeDirState Function(String path) stateOf,
  required Map<String, String> gitByPath,
  required Set<String> changedPaths,
  required Set<String> changedDirs,
}) {
  final lines = <FileTreeLine>[];
  final deletedByDir = <String, Set<String>>{};
  for (final item in gitByPath.entries) {
    if (item.value != 'D') continue;
    deletedByDir.putIfAbsent(parentDir(item.key), () => <String>{}).add(item.key);
  }

  void walk(String dirPath, int depth) {
    final state = stateOf(dirPath);
    final listing = state.listing;
    if (listing == null) {
      lines.add(
        FileTreeMessageLine(
          kind: state.error == null ? FileTreeMessageKind.loading : FileTreeMessageKind.failed,
          depth: depth,
          path: dirPath,
          message: state.error,
        ),
      );
      return;
    }
    final files = <FileTreeEntryLine>[];
    for (final entry in listing.entries) {
      final gitCode = gitByPath[entry.path];
      if (entry.isDir) {
        lines.add(
          FileTreeEntryLine(entry: entry, depth: depth, gitCode: gitCode, changed: changedDirs.contains(entry.path)),
        );
        if (expanded.contains(entry.path)) walk(entry.path, depth + 1);
      } else {
        files.add(
          FileTreeEntryLine(entry: entry, depth: depth, gitCode: gitCode, changed: changedPaths.contains(entry.path)),
        );
      }
    }
    final names = {for (final entry in listing.entries) entry.name};
    var merged = false;
    for (final path in deletedByDir[dirPath] ?? const <String>{}) {
      final name = baseName(path);
      if (names.contains(name)) continue;
      files.add(
        FileTreeEntryLine(
          entry: FileTreeEntry(name: name, path: path, kind: 'file'),
          depth: depth,
          gitCode: 'D',
          absent: true,
        ),
      );
      merged = true;
    }
    if (merged) files.sort((a, b) => a.entry.name.toLowerCase().compareTo(b.entry.name.toLowerCase()));
    lines.addAll(files);
    if (listing.entries.isEmpty) {
      lines.add(FileTreeMessageLine(kind: FileTreeMessageKind.empty, depth: depth, path: dirPath));
    } else if (listing.truncated) {
      lines.add(FileTreeMessageLine(kind: FileTreeMessageKind.truncated, depth: depth, path: dirPath));
    }
  }

  walk(_stripSlash(root), 0);
  return lines;
}

/// 树内「新建」输入框插在哪：目标目录行之后、其子树末尾（目录自己的加载 / 空目录状态行也算在内）；根目录排在全部行之后
int fileTreeNewInputIndex(List<FileTreeLine> lines, {required String root, required String parentPath}) {
  final parent = _stripSlash(parentPath);
  var index = 0;
  var depth = -1;
  if (parent != _stripSlash(root)) {
    final found = lines.indexWhere((line) => line is FileTreeEntryLine && line.entry.path == parent);
    if (found < 0) return lines.length;
    depth = (lines[found] as FileTreeEntryLine).depth;
    index = found + 1;
  }
  while (index < lines.length && lines[index].depth > depth) {
    index += 1;
  }
  return index;
}

/// 「重命名」输入框占原行的位置；行不在（被折叠或已消失）返回 -1
int fileTreeRenameIndex(List<FileTreeLine> lines, String path) =>
    lines.indexWhere((line) => line is FileTreeEntryLine && line.entry.path == path);
