/// `POST /api/agents/fs/tree` 的目录项：目录 size 恒 0，mtime 为 Unix 秒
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
    return GitUnavailable(
      reason: map['reason'] as String? ?? 'failed',
      detail: detail is String ? detail : null,
    );
  }
}

class GitStatusEntry {
  const GitStatusEntry({required this.path, required this.code, this.from});

  final String path;
  final String code;
  final String? from;

  factory GitStatusEntry.fromJson(Map<String, dynamic> raw) => GitStatusEntry(
    path: raw['path'] as String,
    code: raw['code'] as String,
    from: raw['from'] as String?,
  );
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
