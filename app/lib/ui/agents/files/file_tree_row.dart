import 'package:material_ui/material_ui.dart';

import '../../../state/file_tree.dart';
import '../../common/context_menu_region.dart';
import '../../theme/status_colors.dart';
import '../list_groups.dart';
import '../../common/format.dart';

Color gitCodeColor(AppStatusColors colors, String code) => switch (code) {
  'A' || '?' => colors.gitAdded,
  'D' => colors.gitDeleted,
  'R' => colors.gitRenamed,
  'U' => colors.gitConflict,
  _ => colors.gitModified,
};

const _codeExts = {
  'dart',
  'ts',
  'tsx',
  'js',
  'jsx',
  'mjs',
  'py',
  'rs',
  'go',
  'java',
  'kt',
  'c',
  'h',
  'cc',
  'cpp',
  'hpp',
  'cs',
  'rb',
  'php',
  'swift',
  'css',
  'scss',
  'html',
  'vue',
  'svelte',
};
const _dataExts = {'json', 'jsonc', 'yaml', 'yml', 'toml', 'xml', 'ini', 'lock', 'env', 'cfg'};
const _imageExts = {'png', 'jpg', 'jpeg', 'gif', 'webp', 'svg', 'ico', 'bmp'};
const _shellExts = {'sh', 'bash', 'zsh', 'fish'};
const _textExts = {'md', 'markdown', 'txt', 'rst', 'log'};

IconData treeFileIcon(String name) {
  final dot = name.lastIndexOf('.');
  final ext = dot < 0 ? '' : name.substring(dot + 1).toLowerCase();
  if (_codeExts.contains(ext)) return Icons.code;
  if (_dataExts.contains(ext)) return Icons.data_object;
  if (_imageExts.contains(ext)) return Icons.image_outlined;
  if (_shellExts.contains(ext)) return Icons.terminal;
  if (_textExts.contains(ext)) return Icons.article_outlined;
  return Icons.description_outlined;
}

String formatFileMtime(int millis) => formatMessageTime(DateTime.fromMillisecondsSinceEpoch(millis));

/// 单行紧凑（VS Code 式）：chevron 或扩展名图标 + 名称（git 色，删除划线，dotfile 淡化）+ 本会话改动点 + 字母徽标；大小与时间只在 tooltip。
/// selected = 正在预览列里打开的文件；右键弹出操作菜单
class FileTreeRow extends StatelessWidget {
  const FileTreeRow({
    required this.line,
    required this.expanded,
    this.selected = false,
    this.onToggle,
    this.onOpen,
    this.onSecondaryTap,
    super.key,
  });

  final FileTreeEntryLine line;
  final bool expanded;
  final bool selected;
  final VoidCallback? onToggle;
  final VoidCallback? onOpen;
  final ValueChanged<Offset>? onSecondaryTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final colors = AppStatusColors.of(context);
    final entry = line.entry;
    final code = line.gitCode;
    final gitColor = code == null ? null : gitCodeColor(colors, code);
    final nameColor = gitColor ?? (entry.name.startsWith('.') ? colors.muted : null);
    final meta = entry.isDir ? null : '${formatByteSize(entry.size)} · ${formatFileMtime(entry.mtime)}';
    return Tooltip(
      message: meta == null ? entry.path : '${entry.path}\n$meta',
      waitDuration: const Duration(milliseconds: 500),
      child: ContextMenuRegion(
        onContextMenu: onSecondaryTap,
        child: Material(
          color: selected ? scheme.surfaceContainerHigh : scheme.surface.withValues(alpha: 0),
          child: InkWell(
            onTap: entry.isDir ? onToggle : onOpen,
            child: SizedBox(
              height: 26,
              child: Padding(
                padding: EdgeInsets.only(left: 4 + line.depth * 12.0),
                child: Row(
                  children: [
                    SizedBox(
                      width: 18,
                      child: Center(
                        child: entry.isDir
                            ? Icon(
                                expanded ? Icons.expand_more : Icons.chevron_right,
                                size: 16,
                                color: gitColor ?? colors.muted,
                              )
                            : Icon(treeFileIcon(entry.name), size: 15, color: gitColor ?? scheme.onSurfaceVariant),
                      ),
                    ),
                    const SizedBox(width: 4),
                    Expanded(
                      child: Text(
                        entry.name,
                        style: TextStyle(
                          fontFamily: 'monospace',
                          fontSize: 12.5,
                          color: nameColor,
                          decoration: code == 'D' ? TextDecoration.lineThrough : null,
                          decorationColor: nameColor,
                        ),
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    if (line.changed)
                      Semantics(
                        label: '本会话改动',
                        container: true,
                        child: Container(
                          width: 6,
                          height: 6,
                          decoration: BoxDecoration(color: scheme.primary, shape: BoxShape.circle),
                        ),
                      ),
                    if (code != null) ...[
                      const SizedBox(width: 6),
                      SizedBox(
                        width: 12,
                        child: Text(
                          code,
                          style: TextStyle(fontFamily: 'monospace', fontSize: 11, color: gitColor),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// 状态行：加载中 / 读取失败（带重试）/ 截断提示 / 空目录
class FileTreeMessageRow extends StatelessWidget {
  const FileTreeMessageRow({required this.line, this.onRetry, super.key});

  final FileTreeMessageLine line;
  final VoidCallback? onRetry;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final failed = line.kind == FileTreeMessageKind.failed;
    final text = switch (line.kind) {
      FileTreeMessageKind.loading => '加载中…',
      FileTreeMessageKind.truncated => '仅显示前 500 项',
      FileTreeMessageKind.empty => '空目录',
      FileTreeMessageKind.failed => line.message ?? '读取目录失败',
    };
    return Padding(
      padding: EdgeInsets.only(left: 26 + line.depth * 12.0),
      child: Row(
        children: [
          Expanded(
            child: Text(
              text,
              style: theme.textTheme.bodySmall?.copyWith(
                color: failed ? theme.colorScheme.error : theme.colorScheme.onSurfaceVariant,
              ),
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
            ),
          ),
          if (failed && onRetry != null)
            TextButton(
              onPressed: onRetry,
              style: TextButton.styleFrom(
                visualDensity: VisualDensity.compact,
                padding: const EdgeInsets.symmetric(horizontal: 8),
              ),
              child: const Text('重试'),
            ),
        ],
      ),
    );
  }
}

/// 树头：根目录名 + git 提示 + 刷新
class FileTreeToolbar extends StatelessWidget {
  const FileTreeToolbar({required this.root, required this.hint, required this.onRefresh, this.hintDetail, super.key});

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
    final hintStyle = theme.textTheme.labelSmall?.copyWith(color: theme.colorScheme.onSurfaceVariant);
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
                ? Text(hint, style: hintStyle)
                : Tooltip(
                    message: hintDetail,
                    child: Text(hint, style: hintStyle),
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
