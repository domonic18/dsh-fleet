/// `POST /api/agents/fs/tree` 的目录项：目录 size 恒 0，mtime 为 Unix 毫秒（服务端 `stat.mtimeMs`）
class FileTreeEntry {
  const FileTreeEntry({required this.name, required this.path, required this.kind, this.size = 0, this.mtime = 0});

  final String name;
  final String path;
  final String kind;
  final int size;
  final int mtime;

  bool get isDir => kind == 'dir';

  factory FileTreeEntry.fromJson(Map<String, dynamic> raw) => FileTreeEntry(
    name: raw['name'] as String,
    path: raw['path'] as String,
    kind: raw['kind'] as String,
    size: (raw['size'] as num?)?.toInt() ?? 0,
    mtime: (raw['mtime'] as num?)?.toInt() ?? 0,
  );
}

class FileTreeListing {
  const FileTreeListing({required this.path, required this.entries, required this.truncated});

  final String path;
  final List<FileTreeEntry> entries;
  final bool truncated;

  factory FileTreeListing.fromJson(Map<String, dynamic> raw) => FileTreeListing(
    path: raw['path'] as String,
    entries: (raw['entries'] as List).cast<Map<String, dynamic>>().map(FileTreeEntry.fromJson).toList(),
    truncated: raw['truncated'] == true,
  );
}

/// `POST /api/agents/fs/find` 的结果：相对 root 的文件路径（已按命中方式排序）
class FileFindListing {
  const FileFindListing({required this.paths, required this.truncated});

  final List<String> paths;
  final bool truncated;

  factory FileFindListing.fromJson(Map<String, dynamic> raw) =>
      FileFindListing(paths: (raw['paths'] as List).cast<String>(), truncated: raw['truncated'] == true);
}

/// `POST /api/agents/fs/read` 的 file：文本 / 图片（字节经 fs/file 取）/ 不可预览
sealed class FileContent {
  const FileContent({required this.path, required this.name, required this.size, required this.mtime});

  final String path;
  final String name;
  final int size;
  // Unix 毫秒（与服务端 fs/tree、fs/read 一致）
  final int mtime;

  /// 所在目录；直接位于根目录下的文件为 /
  String get directory {
    final index = path.lastIndexOf('/');
    return index <= 0 ? '/' : path.substring(0, index);
  }

  factory FileContent.fromJson(dynamic raw) {
    final map = raw is Map<String, dynamic> ? raw : const <String, dynamic>{};
    final base = _FileBase(
      path: map['path'] as String,
      name: map['name'] as String,
      size: (map['size'] as num?)?.toInt() ?? 0,
      mtime: (map['mtime'] as num?)?.toInt() ?? 0,
    );
    return switch (map['kind']) {
      'text' => TextFileContent(
        path: base.path,
        name: base.name,
        size: base.size,
        mtime: base.mtime,
        text: map['content'] as String,
        truncated: map['truncated'] == true,
      ),
      'image' => ImageFileContent(path: base.path, name: base.name, size: base.size, mtime: base.mtime),
      _ => UnsupportedFileContent(
        path: base.path,
        name: base.name,
        size: base.size,
        mtime: base.mtime,
        reason: map['reason'] as String? ?? 'binary',
      ),
    };
  }
}

class _FileBase {
  const _FileBase({required this.path, required this.name, required this.size, required this.mtime});

  final String path;
  final String name;
  final int size;
  final int mtime;
}

class TextFileContent extends FileContent {
  const TextFileContent({
    required super.path,
    required super.name,
    required super.size,
    required super.mtime,
    required this.text,
    required this.truncated,
  });

  final String text;
  // 超出预览上限只给了开头
  final bool truncated;
}

class ImageFileContent extends FileContent {
  const ImageFileContent({required super.path, required super.name, required super.size, required super.mtime});
}

/// reason：binary（二进制）/ not-utf8（不是 UTF-8 文本）
class UnsupportedFileContent extends FileContent {
  const UnsupportedFileContent({
    required super.path,
    required super.name,
    required super.size,
    required super.mtime,
    required this.reason,
  });

  final String reason;
}

/// `POST /api/agents/git/status` 的 status：仓库可读 / 不可用（带原因）
sealed class GitStatusDto {
  const GitStatusDto();

  static GitStatusDto fromJson(dynamic raw) {
    if (raw is Map<String, dynamic> && raw['kind'] == 'repository') {
      return GitRepository(
        root: raw['root'] as String,
        entries: (raw['entries'] as List).cast<Map<String, dynamic>>().map(GitStatusEntry.fromJson).toList(),
        truncated: raw['truncated'] == true,
      );
    }
    final map = raw is Map<String, dynamic> ? raw : const <String, dynamic>{};
    final detail = map['detail'];
    return GitUnavailable(reason: map['reason'] as String? ?? 'failed', detail: detail is String ? detail : null);
  }
}

class DirEntry {
  const DirEntry({required this.name, required this.path});

  final String name;
  final String path;
}

/// 目录选择弹窗的一级目录列表（`POST fs/list`）
class DirListing {
  const DirListing({required this.path, required this.dirs, this.parent});

  final String path;
  final String? parent;
  final List<DirEntry> dirs;
}

class GitStatusEntry {
  const GitStatusEntry({required this.path, required this.code, this.from});

  final String path;
  final String code;
  final String? from;

  factory GitStatusEntry.fromJson(Map<String, dynamic> raw) =>
      GitStatusEntry(path: raw['path'] as String, code: raw['code'] as String, from: raw['from'] as String?);
}

class GitRepository extends GitStatusDto {
  const GitRepository({required this.root, required this.entries, required this.truncated});

  final String root;
  final List<GitStatusEntry> entries;
  final bool truncated;
}

class GitUnavailable extends GitStatusDto {
  const GitUnavailable({required this.reason, this.detail});

  final String reason;
  final String? detail;
}
