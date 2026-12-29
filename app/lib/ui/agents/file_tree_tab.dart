import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../client/api.dart';
import '../../client/dto_file_tree.dart';
import '../../state/file_tree.dart';
import '../../state/timeline.dart';
import 'diff_card.dart';
import 'file_tree_row.dart';

const _refreshDebounce = Duration(milliseconds: 180);

/// 详情面板「文件」tab：工作区目录的懒加载树 + git 着色 + 本会话改动标记；工具收尾 / 回合结束后防抖自动刷新
class FileTreeTab extends ConsumerStatefulWidget {
  const FileTreeTab({required this.rootPath, required this.diffs, required this.toolRevision, required this.running, super.key});

  final String rootPath;
  final List<DiffInfo> diffs;
  final int toolRevision;
  final bool running;

  @override
  ConsumerState<FileTreeTab> createState() => _FileTreeTabState();
}

class _FileTreeTabState extends ConsumerState<FileTreeTab> {
  final _expanded = <String>{};
  Timer? _refreshTimer;

  @override
  void didUpdateWidget(FileTreeTab oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.rootPath != widget.rootPath) {
      _refreshTimer?.cancel();
      _expanded.clear();
      return;
    }
    // 新落地的改动：展开所在目录让标记可见
    if (widget.diffs.length > oldWidget.diffs.length) {
      for (final diff in widget.diffs.sublist(oldWidget.diffs.length)) {
        _expanded.addAll(ancestorDirs(widget.rootPath, resolveTreePath(widget.rootPath, diff.path)));
      }
    }
    if (widget.toolRevision != oldWidget.toolRevision || widget.running != oldWidget.running) {
      _refreshTimer?.cancel();
      _refreshTimer = Timer(_refreshDebounce, _refresh);
    }
  }

  @override
  void dispose() {
    _refreshTimer?.cancel();
    super.dispose();
  }

  void _refresh() {
    if (!mounted) return;
    ref.invalidate(fileTreeProvider);
    ref.invalidate(gitStatusProvider(widget.rootPath));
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
    final gitCodes = git is GitRepository ? gitCodesByPath(git, widget.rootPath) : (codes: const <String, String>{}, changed: 0);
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
    final gitError = gitAsync.error;
    return Column(
      children: [
        _TreeToolbar(
          root: widget.rootPath,
          hint: gitAsync.hasError ? 'git 状态不可用' : gitHintLabel(git, changed: gitCodes.changed),
          hintDetail: git is GitUnavailable ? git.detail : (gitError is ApiException ? gitError.message : null),
          onRefresh: _refresh,
        ),
        Expanded(
          child: ListView.builder(
            padding: const EdgeInsets.fromLTRB(4, 0, 4, 12),
            itemCount: lines.length,
            itemBuilder: (context, index) => switch (lines[index]) {
              FileTreeEntryLine line => _entryRow(line, latestDiff),
              final FileTreeMessageLine line => FileTreeMessageRow(
                line: line,
                onRetry: line.kind == FileTreeMessageKind.failed ? () => ref.invalidate(fileTreeProvider(line.path)) : null,
              ),
            },
          ),
        ),
      ],
    );
  }

  Widget _entryRow(FileTreeEntryLine line, Map<String, DiffInfo> latestDiff) {
    final path = line.entry.path;
    final diff = latestDiff[path];
    return FileTreeRow(
      line: line,
      expanded: _expanded.contains(path),
      onToggle: () => setState(() {
        if (!_expanded.remove(path)) _expanded.add(path);
      }),
      onOpen: diff == null ? null : () => showDiffDialog(context, diff),
    );
  }
}

class _TreeToolbar extends StatelessWidget {
  const _TreeToolbar({required this.root, required this.hint, required this.onRefresh, this.hintDetail});

  final String root;
  final String? hint;
  final String? hintDetail;
  final VoidCallback onRefresh;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final parts = root.split('/').where((part) => part.isNotEmpty);
    final hint = this.hint;
    final hintDetail = this.hintDetail;
    return SizedBox(
      height: 32,
      child: Row(
        children: [
          const SizedBox(width: 10),
          Icon(Icons.snippet_folder_outlined, size: 14, color: theme.colorScheme.onSurfaceVariant),
          const SizedBox(width: 6),
          Expanded(
            child: Tooltip(
              message: root,
              child: Text(
                parts.isEmpty ? '/' : parts.last,
                style: theme.textTheme.labelMedium?.copyWith(fontWeight: FontWeight.w600, fontFamily: 'monospace'),
                overflow: TextOverflow.ellipsis,
              ),
            ),
          ),
          if (hint != null)
            hintDetail == null
                ? Text(hint, style: theme.textTheme.labelSmall?.copyWith(color: theme.colorScheme.onSurfaceVariant))
                : Tooltip(
                    message: hintDetail,
                    child: Text(hint, style: theme.textTheme.labelSmall?.copyWith(color: theme.colorScheme.onSurfaceVariant)),
                  ),
          IconButton(
            onPressed: onRefresh,
            icon: const Icon(Icons.refresh, size: 16),
            tooltip: '刷新',
            visualDensity: VisualDensity.compact,
            padding: EdgeInsets.zero,
            constraints: const BoxConstraints.tightFor(width: 28, height: 28),
          ),
        ],
      ),
    );
  }
}
