import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../client/dto_file_tree.dart';
import '../../../state/file_preview.dart';
import '../../../state/file_tree.dart';
import '../../common/copy_button.dart';
import '../../common/segmented_pill.dart';
import 'file_tree_row.dart' show treeFileIcon;

const _toggleWidth = 112.0;

/// 标题栏的文件预览段：文件胶囊（图标 + 文件名 + 关闭）靠左；右侧是复制全文与 markdown 的「源码 / 预览」切换
class FilePreviewStrip extends ConsumerWidget {
  const FilePreviewStrip({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final preview = ref.watch(activeFilePreviewProvider);
    final path = preview?.path;
    if (preview == null || path == null) return const SizedBox.shrink();
    final scheme = Theme.of(context).colorScheme;
    final name = baseName(path);
    final content = ref.watch(fileContentProvider(path)).value;
    return Row(
      children: [
        Expanded(
          child: Align(
            alignment: Alignment.centerLeft,
            child: Tooltip(
              message: path,
              child: Container(
                key: const Key('file-preview-title'),
                height: 26,
                padding: const EdgeInsets.only(left: 10, right: 4),
                decoration: BoxDecoration(color: scheme.surfaceContainer, borderRadius: BorderRadius.circular(10)),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(treeFileIcon(name), size: 14, color: scheme.onSurfaceVariant),
                    const SizedBox(width: 6),
                    Flexible(
                      child: Text(
                        name,
                        style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: scheme.onSurface),
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    const SizedBox(width: 2),
                    IconButton(
                      tooltip: '关闭预览',
                      onPressed: () => ref.read(filePreviewProvider.notifier).close(),
                      iconSize: 14,
                      padding: EdgeInsets.zero,
                      visualDensity: VisualDensity.compact,
                      constraints: const BoxConstraints.tightFor(width: 20, height: 20),
                      style: IconButton.styleFrom(
                        foregroundColor: scheme.onSurfaceVariant,
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(5)),
                        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                      ),
                      icon: const Icon(Icons.close),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
        if (content case TextFileContent(:final text)) ...[const SizedBox(width: 4), CopyButton(text, tooltip: '复制全文')],
        if (isMarkdownFile(name)) ...[
          const SizedBox(width: 4),
          SizedBox(
            width: _toggleWidth,
            child: SegmentedPill<bool>(
              height: 24,
              segments: const [PillSegment(true, '源码'), PillSegment(false, '预览')],
              selected: preview.source,
              onChanged: (_) => ref.read(filePreviewProvider.notifier).toggleSource(),
            ),
          ),
        ],
      ],
    );
  }
}
