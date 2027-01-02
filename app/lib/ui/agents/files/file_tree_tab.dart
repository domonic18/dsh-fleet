import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../client/api.dart';
import '../../../client/dto_file_tree.dart';
import '../../../state/file_ops.dart';
import '../../../state/file_preview.dart';
import '../../../state/file_tree.dart';
import '../../../state/list_rules.dart';
import '../../../state/timeline.dart';
import '../../common/context_menu_region.dart';
import '../../common/notices.dart';
import '../diff_card.dart';
import 'file_tree_filter.dart';
import 'file_tree_inline_input.dart';
import 'file_tree_menu.dart';
import 'file_tree_row.dart';

const _refreshDebounce = Duration(milliseconds: 180);

/// 详情面板「文件」tab：工作区目录的懒加载树 + git 着色 + 本会话改动标记。
/// 点文件在预览列打开；右键给新建 / 复制路径 / 重命名 / 删除；工具收尾 / 回合结束后防抖自动刷新
class FileTreeTab extends ConsumerStatefulWidget {
  const FileTreeTab({
    required this.rootPath,
    required this.diffs,
    required this.finishedTools,
    required this.running,
    super.key,
  });

  final String rootPath;
  final List<DiffInfo> diffs;
  final int finishedTools;
  final bool running;

  @override
  ConsumerState<FileTreeTab> createState() => _FileTreeTabState();
}

class _FileTreeTabState extends ConsumerState<FileTreeTab> {
  final _expanded = <String>{};
  final _filter = TextEditingController();
  Timer? _filterTimer;
  Timer? _refreshTimer;
  String _query = '';
  FileTreeInput? _input;
  // 失焦提交失败还回的输入框不抢焦点（用户已经点到别处去了）
  bool _inputAutofocus = true;

  String get _root => normalizeDirPath(widget.rootPath);

  @override
  void didUpdateWidget(FileTreeTab oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.rootPath != widget.rootPath) {
      _refreshTimer?.cancel();
      _filterTimer?.cancel();
      _filter.clear();
      _expanded.clear();
      _input = null;
      _query = '';
      return;
    }
    // 新落地的改动：展开所在目录让标记可见
    if (widget.diffs.length > oldWidget.diffs.length) {
      for (final diff in widget.diffs.sublist(oldWidget.diffs.length)) {
        _expanded.addAll(ancestorDirs(widget.rootPath, resolveTreePath(widget.rootPath, diff.path)));
      }
    }
    if (widget.finishedTools != oldWidget.finishedTools || widget.running != oldWidget.running) {
      _refreshTimer?.cancel();
      _refreshTimer = Timer(_refreshDebounce, _refresh);
    }
  }

  @override
  void dispose() {
    _refreshTimer?.cancel();
    _filterTimer?.cancel();
    _filter.dispose();
    super.dispose();
  }

  // 过滤词防抖后生效；清空立即恢复树
  void _onFilterChanged(String value) {
    _filterTimer?.cancel();
    final query = value.trim();
    if (query.isEmpty) return setState(() => _query = '');
    _filterTimer = Timer(_refreshDebounce, () {
      if (mounted) setState(() => _query = query);
    });
  }

  // 命中项：展开所在目录（清掉过滤后树里就在眼前），并在预览列打开
  void _openMatch(String relative) {
    final path = _root == '/' ? '/$relative' : '$_root/$relative';
    setState(() => _expanded.addAll(ancestorDirs(widget.rootPath, path)));
    ref.read(filePreviewProvider.notifier).open(workspacePath: widget.rootPath, path: path);
  }

  void _openFirstMatch() {
    final first = ref.read(fileFindProvider((_root, _query))).value?.paths.firstOrNull;
    if (first != null) _openMatch(first);
  }

  void _refresh() {
    if (mounted) ref.read(fileOpsProvider).refresh(widget.rootPath);
  }

  void _open(FileTreeEntry entry) =>
      ref.read(filePreviewProvider.notifier).open(workspacePath: widget.rootPath, path: entry.path);

  void _toggle(String path) => setState(() {
    if (!_expanded.remove(path)) _expanded.add(path);
  });

  // 新建落点与 orca 一致：右键目录建在它里面（没展开先展开，输入框插在它的子树里），右键文件建成它的同级；空白处右键建在根目录
  void _startNew(FileTreeInputKind kind, FileTreeEntryLine? line) {
    final entry = line?.entry;
    final inside = entry != null && entry.isDir;
    setState(() {
      if (inside) _expanded.add(entry.path);
      _inputAutofocus = true;
      _input = FileTreeInput(
        kind: kind,
        parentPath: entry == null ? _root : (inside ? entry.path : parentDir(entry.path)),
        depth: line == null ? 0 : (inside ? line.depth + 1 : line.depth),
      );
    });
  }

  void _startRename(FileTreeEntryLine line) => setState(() {
    _inputAutofocus = true;
    _input = FileTreeInput(
      kind: FileTreeInputKind.rename,
      parentPath: parentDir(line.entry.path),
      depth: line.depth,
      path: line.entry.path,
      text: line.entry.name,
    );
  });

  void _closeInput() => setState(() => _input = null);

  Future<void> _submitInput(String value, {required bool fromBlur}) async {
    final input = _input;
    if (input == null) return;
    final path = input.path;
    if (path != null && value == input.text) return _closeInput();
    final problem = entryNameProblem(value);
    if (problem != null) {
      showNotice(context, problem);
      return _returnInput(input.withText(value), refocus: !fromBlur);
    }
    final ops = ref.read(fileOpsProvider);
    setState(() => _input = null);
    try {
      if (path == null) {
        await ops.create(
          root: widget.rootPath,
          parentPath: input.parentPath,
          name: value,
          dir: input.kind == FileTreeInputKind.folder,
        );
      } else {
        final target = await ops.rename(root: widget.rootPath, path: path, name: value);
        if (mounted) {
          setState(() {
            for (final expanded in _expanded.where((p) => p == path || p.startsWith('$path/')).toList()) {
              _expanded.remove(expanded);
              _expanded.add('$target${expanded.substring(path.length)}');
            }
          });
        }
      }
    } on ApiException catch (error) {
      if (!mounted) return;
      showNotice(context, error.message);
      _returnInput(input.withText(value), refocus: !fromBlur);
    }
  }

  // 出错把输入框连同名目还回去：实例是新的，key 跟着换会重建并按需重新聚焦，改一改就能重试
  void _returnInput(FileTreeInput input, {required bool refocus}) => setState(() {
    _input = input;
    _inputAutofocus = refocus;
  });

  Future<void> _rowMenu(Offset position, FileTreeEntryLine line, DiffInfo? diff) async {
    final action = await showFileTreeMenu(context, position: position, canViewDiff: diff != null);
    if (!mounted || action == null) return;
    switch (action) {
      case FileTreeAction.newFile:
        _startNew(FileTreeInputKind.file, line);
      case FileTreeAction.newFolder:
        _startNew(FileTreeInputKind.folder, line);
      case FileTreeAction.copyPath:
        copyToClipboard(context, line.entry.path, '已复制路径');
      case FileTreeAction.copyRelativePath:
        copyToClipboard(context, relativePathTo(widget.rootPath, line.entry.path), '已复制相对路径');
      case FileTreeAction.viewDiff:
        showDiffDialog(context, diff!);
      case FileTreeAction.rename:
        _startRename(line);
      case FileTreeAction.delete:
        deleteFileEntryFlow(context, ref, root: widget.rootPath, path: line.entry.path);
    }
  }

  Future<void> _backgroundMenu(Offset position) async {
    final action = await showFileTreeBackgroundMenu(context, position: position);
    if (!mounted || action == null) return;
    if (action == FileTreeAction.newFile) _startNew(FileTreeInputKind.file, null);
    if (action == FileTreeAction.newFolder) _startNew(FileTreeInputKind.folder, null);
  }

  // 刷新期间保留旧值不闪烁；Riverpod 3 失败后会带 error 的 loading 态自动退避重试，这里按失败直接显示，手动重试按钮仍在
  FileTreeDirState _stateOf(AsyncValue<FileTreeListing> async) {
    final listing = async.value;
    if (listing != null) return FileTreeDirState.ready(listing);
    final error = async.error;
    if (error != null) return FileTreeDirState.failed(error is ApiException ? error.message : '读取目录失败');
    return const FileTreeDirState.loading();
  }

  @override
  Widget build(BuildContext context) {
    final gitAsync = ref.watch(gitStatusProvider(widget.rootPath));
    final git = gitAsync.value;
    final gitCodes = git is GitRepository
        ? gitCodesByPath(git, widget.rootPath)
        : (codes: const <String, String>{}, changed: 0);
    final changedPaths = {for (final diff in widget.diffs) resolveTreePath(widget.rootPath, diff.path)};
    final changedDirs = {for (final path in changedPaths) ...ancestorDirs(widget.rootPath, path)};
    final lines = buildFileTreeLines(
      root: widget.rootPath,
      expanded: _expanded,
      stateOf: (path) => _stateOf(ref.watch(fileTreeProvider(path))),
      gitByPath: gitCodes.codes,
      changedPaths: changedPaths,
      changedDirs: changedDirs,
    );
    // 同一文件多次改动取最后一次
    final latestDiff = {for (final diff in widget.diffs) resolveTreePath(widget.rootPath, diff.path): diff};
    final selectedPath = ref.watch(activeFilePreviewProvider)?.path;
    // 行内输入的位置：新建插在目标目录子树之后（多出一行），重命名直接占原行
    final input = _input;
    final renamePath = input?.kind == FileTreeInputKind.rename ? input!.path : null;
    final insertIndex = input != null && renamePath == null
        ? fileTreeNewInputIndex(lines, root: widget.rootPath, parentPath: input.parentPath)
        : null;
    final gitError = gitAsync.error;
    return Column(
      children: [
        FileTreeToolbar(
          root: widget.rootPath,
          hint: gitAsync.hasError ? 'git 状态不可用' : gitHintLabel(git, changed: gitCodes.changed),
          hintDetail: git is GitUnavailable ? git.detail : (gitError is ApiException ? gitError.message : null),
          onRefresh: _refresh,
        ),
        FileTreeFilterField(controller: _filter, onChanged: _onFilterChanged, onSubmitted: _openFirstMatch),
        Expanded(
          child: _query.isEmpty
              ? _tree(
                  lines,
                  insertIndex: insertIndex,
                  renamePath: renamePath,
                  latestDiff: latestDiff,
                  selectedPath: selectedPath,
                )
              : FileTreeMatchList(
                  root: _root,
                  query: _query,
                  gitCodes: gitCodes.codes,
                  selectedPath: selectedPath,
                  onOpen: _openMatch,
                ),
        ),
      ],
    );
  }

  Widget _tree(
    List<FileTreeLine> lines, {
    required int? insertIndex,
    required String? renamePath,
    required Map<String, DiffInfo> latestDiff,
    required String? selectedPath,
  }) {
    final input = _input;
    return ContextMenuRegion(
      behavior: HitTestBehavior.translucent,
      onContextMenu: _backgroundMenu,
      child: ListView.builder(
        padding: const EdgeInsets.fromLTRB(4, 0, 4, 12),
        itemCount: lines.length + (insertIndex == null ? 0 : 1),
        itemBuilder: (context, index) {
          if (insertIndex != null && index == insertIndex) return _inputRow(input, _inputAutofocus);
          final lineIndex = insertIndex != null && index > insertIndex ? index - 1 : index;
          final FileTreeLine line = lines[lineIndex];
          if (line is FileTreeEntryLine && line.entry.path == renamePath) return _inputRow(input, _inputAutofocus);
          return switch (line) {
            FileTreeEntryLine() => _entryRow(line, latestDiff, selectedPath),
            final FileTreeMessageLine message => FileTreeMessageRow(
              line: message,
              onRetry: message.kind == FileTreeMessageKind.failed
                  ? () => ref.invalidate(fileTreeProvider(message.path))
                  : null,
            ),
          };
        },
      ),
    );
  }

  // 输入框上右键不落到空白处菜单，留给浏览器原生菜单（粘贴文件名）
  Widget _inputRow(FileTreeInput? input, bool autofocus) => ContextMenuRegion(
    child: FileTreeInlineInput(
      key: ValueKey(input),
      kind: input!.kind,
      depth: input.depth,
      initialName: input.text,
      autofocus: autofocus,
      onSubmit: (value, {required bool fromBlur}) => _submitInput(value, fromBlur: fromBlur),
      onCancel: _closeInput,
    ),
  );

  Widget _entryRow(FileTreeEntryLine line, Map<String, DiffInfo> latestDiff, String? selectedPath) {
    final entry = line.entry;
    return FileTreeRow(
      line: line,
      expanded: _expanded.contains(entry.path),
      selected: !line.absent && entry.path == selectedPath,
      onToggle: () => _toggle(entry.path),
      // git 记为删除且磁盘上已没有的文件没内容可看
      onOpen: entry.isDir || line.absent ? null : () => _open(entry),
      onSecondaryTap: (position) => _rowMenu(position, line, latestDiff[entry.path]),
    );
  }
}
