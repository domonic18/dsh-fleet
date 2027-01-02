import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../client/api.dart';
import '../../../state/file_tree.dart';
import '../../theme/status_colors.dart';
import 'file_tree_row.dart';

/// 文件树过滤框：输入文件名即定位；回车打开第一个命中
class FileTreeFilterField extends StatelessWidget {
  const FileTreeFilterField({required this.controller, required this.onChanged, required this.onSubmitted, super.key});

  final TextEditingController controller;
  final ValueChanged<String> onChanged;
  final VoidCallback onSubmitted;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final border = OutlineInputBorder(
      borderRadius: BorderRadius.circular(8),
      borderSide: BorderSide(color: scheme.outlineVariant),
    );
    return Padding(
      padding: const EdgeInsets.fromLTRB(8, 0, 8, 6),
      child: TextField(
        controller: controller,
        onChanged: onChanged,
        onSubmitted: (_) => onSubmitted(),
        style: TextStyle(fontSize: 12.5, color: scheme.onSurface),
        decoration: InputDecoration(
          hintText: '过滤文件名',
          hintStyle: TextStyle(fontSize: 12.5, color: scheme.onSurfaceVariant.withValues(alpha: 0.8)),
          isDense: true,
          filled: true,
          fillColor: scheme.surfaceContainerLow,
          prefixIcon: Icon(Icons.search, size: 15, color: scheme.onSurfaceVariant),
          prefixIconConstraints: const BoxConstraints.tightFor(width: 28, height: 24),
          suffixIcon: ValueListenableBuilder<TextEditingValue>(
            valueListenable: controller,
            builder: (context, value, _) => value.text.isEmpty
                ? const SizedBox.shrink()
                : IconButton(
                    onPressed: () {
                      controller.clear();
                      onChanged('');
                    },
                    icon: const Icon(Icons.close, size: 14),
                    tooltip: '清除过滤',
                    visualDensity: VisualDensity.compact,
                    padding: EdgeInsets.zero,
                    constraints: const BoxConstraints.tightFor(width: 24, height: 24),
                  ),
          ),
          suffixIconConstraints: const BoxConstraints.tightFor(width: 28, height: 24),
          contentPadding: const EdgeInsets.symmetric(vertical: 6),
          border: border,
          enabledBorder: border,
        ),
      ),
    );
  }
}

/// 过滤结果：服务端递归找出的文件平铺（目录部分淡化、名称按 git 着色）；点按在预览列打开
class FileTreeMatchList extends ConsumerWidget {
  const FileTreeMatchList({
    required this.root,
    required this.query,
    required this.gitCodes,
    required this.selectedPath,
    required this.onOpen,
    super.key,
  });

  final String root;
  final String query;
  final Map<String, String> gitCodes;
  final String? selectedPath;
  final ValueChanged<String> onOpen;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final args = (root, query);
    final async = ref.watch(fileFindProvider(args));
    final listing = async.value;
    if (listing == null) {
      final error = async.error;
      return FileTreeMessageRow(
        line: FileTreeMessageLine(
          kind: error == null ? FileTreeMessageKind.loading : FileTreeMessageKind.failed,
          depth: 0,
          path: root,
          message: error is ApiException ? error.message : '搜索失败',
        ),
        onRetry: error == null ? null : () => ref.invalidate(fileFindProvider(args)),
      );
    }
    if (listing.paths.isEmpty) {
      return const FileTreeMessageRow(
        line: FileTreeMessageLine(kind: FileTreeMessageKind.empty, depth: 0, path: ''),
      );
    }
    final base = root.length > 1 && root.endsWith('/') ? root.substring(0, root.length - 1) : root;
    return ListView.builder(
      padding: const EdgeInsets.fromLTRB(4, 0, 4, 12),
      itemCount: listing.paths.length + (listing.truncated ? 1 : 0),
      itemBuilder: (context, index) {
        if (index == listing.paths.length) {
          return Padding(
            padding: const EdgeInsets.only(left: 26),
            child: Text('仅显示前 200 个', style: Theme.of(context).textTheme.bodySmall),
          );
        }
        final relative = listing.paths[index];
        final path = base == '/' ? '/$relative' : '$base/$relative';
        return _MatchRow(
          relative: relative,
          path: path,
          code: gitCodes[path],
          selected: path == selectedPath,
          onTap: () => onOpen(relative),
        );
      },
    );
  }
}

class _MatchRow extends StatelessWidget {
  const _MatchRow({
    required this.relative,
    required this.path,
    required this.code,
    required this.selected,
    required this.onTap,
  });

  final String relative;
  final String path;
  final String? code;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final colors = AppStatusColors.of(context);
    final code = this.code;
    final slash = relative.lastIndexOf('/');
    final dir = slash < 0 ? '' : relative.substring(0, slash + 1);
    final name = relative.substring(slash + 1);
    final gitColor = code == null ? null : gitCodeColor(colors, code);
    return Tooltip(
      message: path,
      waitDuration: const Duration(milliseconds: 500),
      child: Material(
        color: selected ? scheme.surfaceContainerHigh : scheme.surface.withValues(alpha: 0),
        child: InkWell(
          onTap: onTap,
          child: SizedBox(
            height: 26,
            child: Padding(
              padding: const EdgeInsets.only(left: 4),
              child: Row(
                children: [
                  SizedBox(
                    width: 18,
                    child: Center(
                      child: Icon(treeFileIcon(name), size: 15, color: gitColor ?? scheme.onSurfaceVariant),
                    ),
                  ),
                  const SizedBox(width: 4),
                  Expanded(
                    child: Text.rich(
                      TextSpan(
                        children: [
                          TextSpan(
                            text: dir,
                            style: TextStyle(color: colors.muted),
                          ),
                          TextSpan(
                            text: name,
                            style: TextStyle(color: gitColor),
                          ),
                        ],
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontFamily: 'monospace', fontSize: 12.5),
                    ),
                  ),
                  if (code != null) ...[
                    const SizedBox(width: 6),
                    Text(
                      code,
                      style: TextStyle(fontFamily: 'monospace', fontSize: 11, color: gitColor),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
