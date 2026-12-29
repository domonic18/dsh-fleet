import 'package:fleet/client/dto_file_tree.dart';
import 'package:fleet/state/file_tree.dart';
import 'package:flutter_test/flutter_test.dart';

FileTreeEntry dir(String path) {
  final name = path.substring(path.lastIndexOf('/') + 1);
  return FileTreeEntry(name: name, path: path, kind: 'dir');
}

FileTreeEntry file(String path, {int size = 0}) {
  final name = path.substring(path.lastIndexOf('/') + 1);
  return FileTreeEntry(name: name, path: path, kind: 'file', size: size, mtime: 1_700_000_000);
}

FileTreeListing listing(String path, List<FileTreeEntry> entries, {bool truncated = false}) =>
    FileTreeListing(path: path, entries: entries, truncated: truncated);

FileTreeDirState Function(String) stateOf(Map<String, FileTreeDirState> states, [List<String>? calls]) => (path) {
  calls?.add(path);
  return states[path] ?? const FileTreeDirState.failed('路径不存在或无法访问');
};

List<String> names(List<FileTreeLine> lines) => [
  for (final line in lines) switch (line) {
    FileTreeEntryLine(:final entry) => entry.name,
    FileTreeMessageLine(:final kind) => kind.name,
  },
];

void main() {
  group('buildFileTreeLines', () {
    test('目录先排、子目录紧跟其目录行、只读取已展开的目录', () {
      final calls = <String>[];
      final lines = buildFileTreeLines(
        root: '/w',
        expanded: {'/w/alpha'},
        stateOf: stateOf({
          '/w': FileTreeDirState.ready(listing('/w', [dir('/w/alpha'), dir('/w/beta'), file('/w/a.md'), file('/w/b.txt', size: 5)])),
          '/w/alpha': FileTreeDirState.ready(listing('/w/alpha', [file('/w/alpha/x.ts')])),
        }, calls),
        gitByPath: const {},
        changedPaths: const {},
        changedDirs: const {},
      );
      expect(names(lines), ['alpha', 'x.ts', 'beta', 'a.md', 'b.txt']);
      expect(calls, ['/w', '/w/alpha']);
      final x = lines[1] as FileTreeEntryLine;
      expect(x.depth, 1);
      expect(x.entry.size, 0);
      expect((lines[4] as FileTreeEntryLine).entry.size, 5);
    });

    test('展开目录加载中 / 失败 / 截断 / 空目录各出一条状态行', () {
      final lines = buildFileTreeLines(
        root: '/w',
        expanded: {'/w/alpha', '/w/beta', '/w/gamma', '/w/delta'},
        stateOf: stateOf({
          '/w': FileTreeDirState.ready(listing('/w', [dir('/w/alpha'), dir('/w/beta'), dir('/w/gamma'), dir('/w/delta')])),
          '/w/alpha': const FileTreeDirState.loading(),
          '/w/beta': const FileTreeDirState.failed('路径不存在或无法访问'),
          '/w/gamma': FileTreeDirState.ready(listing('/w/gamma', [file('/w/gamma/g.txt')], truncated: true)),
          '/w/delta': FileTreeDirState.ready(listing('/w/delta', [])),
        }),
        gitByPath: const {},
        changedPaths: const {},
        changedDirs: const {},
      );
      expect(names(lines), ['alpha', 'loading', 'beta', 'failed', 'gamma', 'g.txt', 'truncated', 'delta', 'empty']);
      final failed = lines[3] as FileTreeMessageLine;
      expect(failed.message, '路径不存在或无法访问');
      expect(failed.path, '/w/beta');
      expect(failed.depth, 1);
    });

    test('根目录读取失败：单条失败行带路径供重试', () {
      final lines = buildFileTreeLines(
        root: '/w',
        expanded: const {},
        stateOf: (_) => const FileTreeDirState.failed('路径不存在或无法访问'),
        gitByPath: const {},
        changedPaths: const {},
        changedDirs: const {},
      );
      expect(lines, hasLength(1));
      final line = lines.single as FileTreeMessageLine;
      expect(line.kind, FileTreeMessageKind.failed);
      expect(line.path, '/w');
      expect(line.depth, 0);
    });

    test('git 删除且磁盘缺失的文件合成 absent 行并入文件段按名排序', () {
      final lines = buildFileTreeLines(
        root: '/w',
        expanded: const {},
        stateOf: stateOf({
          '/w': FileTreeDirState.ready(listing('/w', [dir('/w/src'), file('/w/keep.ts'), file('/w/zz.ts')])),
        }),
        gitByPath: const {'/w/keep.ts': 'M', '/w/src': 'M', '/w/gone.ts': 'D'},
        changedPaths: const {},
        changedDirs: const {},
      );
      expect(names(lines), ['src', 'gone.ts', 'keep.ts', 'zz.ts']);
      final gone = lines[1] as FileTreeEntryLine;
      expect(gone.absent, isTrue);
      expect(gone.gitCode, 'D');
      expect(gone.entry.path, '/w/gone.ts');
      expect((lines[0] as FileTreeEntryLine).gitCode, 'M');
      // 磁盘上仍存在的删除项不重复合成
      final again = buildFileTreeLines(
        root: '/w',
        expanded: const {},
        stateOf: stateOf({
          '/w': FileTreeDirState.ready(listing('/w', [file('/w/gone.ts')])),
        }),
        gitByPath: const {'/w/gone.ts': 'D'},
        changedPaths: const {},
        changedDirs: const {},
      );
      expect(names(again), ['gone.ts']);
      expect((again.single as FileTreeEntryLine).absent, isFalse);
    });

    test('本会话改动：文件行与所在目录行都带 changed', () {
      final lines = buildFileTreeLines(
        root: '/w',
        expanded: const {},
        stateOf: stateOf({
          '/w': FileTreeDirState.ready(listing('/w', [dir('/w/src'), file('/w/a.ts'), file('/w/b.ts')])),
        }),
        gitByPath: const {},
        changedPaths: const {'/w/a.ts'},
        changedDirs: const {'/w/src'},
      );
      expect((lines[0] as FileTreeEntryLine).changed, isTrue);
      expect((lines[1] as FileTreeEntryLine).changed, isTrue);
      expect((lines[2] as FileTreeEntryLine).changed, isFalse);
    });
  });

  group('gitCodesByPath', () {
    const git = GitRepository(
      root: '/repo',
      truncated: false,
      entries: [
        GitStatusEntry(path: 'packages/app/lib/a.ts', code: 'M'),
        GitStatusEntry(path: 'packages/app/lib/new.ts', code: 'A'),
        GitStatusEntry(path: 'packages/app/renamed.ts', code: 'R', from: 'packages/app/old.ts'),
        GitStatusEntry(path: 'packages/app/lib/conf.ts', code: 'U'),
        GitStatusEntry(path: 'outside/README.md', code: 'M'),
      ],
    );

    test('按仓库根换绝对路径、只留工作区内、重命名原路径按删除、目录继承取最高优先级', () {
      final (:codes, :changed) = gitCodesByPath(git, '/repo/packages/app/');
      expect(codes, {
        '/repo/packages/app/lib/a.ts': 'M',
        '/repo/packages/app/lib/new.ts': 'A',
        '/repo/packages/app/renamed.ts': 'R',
        '/repo/packages/app/old.ts': 'D',
        '/repo/packages/app/lib/conf.ts': 'U',
        '/repo/packages/app/lib': 'U',
      });
      // 工作区外的条目不计数
      expect(changed, 5);
    });

    test('工作区不在仓库路径前缀下时为空', () {
      final (:codes, :changed) = gitCodesByPath(git, '/elsewhere');
      expect(codes, isEmpty);
      expect(changed, 0);
    });
  });

  group('路径工具', () {
    test('ancestorDirs：由近及远到 root 之下，root 自身与文件不计', () {
      expect(ancestorDirs('/w', '/w/a/b/c.txt'), ['/w/a/b', '/w/a']);
      expect(ancestorDirs('/w', '/w/c.txt'), isEmpty);
      expect(ancestorDirs('/w/', '/w/a/b/c.txt'), ['/w/a/b', '/w/a']);
      expect(ancestorDirs('/w', '/other/a/c.txt'), isEmpty);
    });

    test('resolveTreePath：绝对路径原样（去尾斜杠），相对路径接在工作目录后', () {
      expect(resolveTreePath('/w', 'lib/a.ts'), '/w/lib/a.ts');
      expect(resolveTreePath('/w/', '/abs/a.ts'), '/abs/a.ts');
    });
  });

  group('gitHintLabel / GitStatusDto.fromJson', () {
    test('仓库：有变更报工作区内数量，无变更不提示，截断提示', () {
      expect(gitHintLabel(null), isNull);
      const repo = GitRepository(root: '/r', entries: [GitStatusEntry(path: 'a', code: 'M')], truncated: false);
      expect(gitHintLabel(repo, changed: 1), '1 处变更');
      expect(gitHintLabel(repo), isNull);
      expect(gitHintLabel(const GitRepository(root: '/r', entries: [], truncated: true)), '变更过多');
    });

    test('不可用原因映射中文；缺省归 failed', () {
      expect(gitHintLabel(const GitUnavailable(reason: 'not-repository')), '非 git 仓库');
      expect(gitHintLabel(const GitUnavailable(reason: 'git-unavailable')), '未检测到 git');
      expect(gitHintLabel(const GitUnavailable(reason: 'timeout')), 'git 状态超时');
      expect(gitHintLabel(const GitUnavailable(reason: 'too-large')), '变更过多');
      expect(gitHintLabel(const GitUnavailable(reason: 'failed')), 'git 状态不可用');
    });

    test('fromJson：仓库 / 不可用 / 畸形输入', () {
      final repo = GitStatusDto.fromJson({
        'kind': 'repository',
        'root': '/repo',
        'entries': [
          {'path': 'a.ts', 'code': 'M'},
          {'path': 'b.ts', 'code': 'R', 'from': 'old.ts'},
        ],
        'truncated': false,
      });
      expect(repo, isA<GitRepository>());
      final entries = (repo as GitRepository).entries;
      expect(entries[1].from, 'old.ts');
      final unavailable = GitStatusDto.fromJson({'kind': 'unavailable', 'reason': 'not-repository', 'detail': 'fatal: not a git repository'});
      expect(unavailable, isA<GitUnavailable>());
      expect((unavailable as GitUnavailable).detail, 'fatal: not a git repository');
      expect(GitStatusDto.fromJson({'kind': 'unavailable'}), isA<GitUnavailable>());
      expect((GitStatusDto.fromJson({'kind': 'unavailable'}) as GitUnavailable).reason, 'failed');
      expect(GitStatusDto.fromJson(null), isA<GitUnavailable>());
    });
  });
}
