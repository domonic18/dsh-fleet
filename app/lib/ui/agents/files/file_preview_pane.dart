import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../client/api.dart';
import '../../../client/dto_file_tree.dart';
import '../../../state/file_preview.dart';
import '../../../state/file_tree.dart';
import '../../../state/session_workspace.dart';
import 'file_preview_views.dart';

const _refreshDebounce = Duration(milliseconds: 180);

/// 对话列与详情面板之间的文件预览列；文件胶囊、关闭与「源码 / 预览」切换在标题栏的 FilePreviewStrip
class FilePreviewPane extends ConsumerStatefulWidget {
  const FilePreviewPane({super.key});

  @override
  ConsumerState<FilePreviewPane> createState() => _FilePreviewPaneState();
}

class _FilePreviewPaneState extends ConsumerState<FilePreviewPane> {
  Timer? _refreshTimer;

  @override
  void dispose() {
    _refreshTimer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    // 工具收尾 / 回合结束后防抖重读：Agent 可能刚改了这个文件
    ref.listen(sessionWorkspaceProvider, (previous, next) {
      if (previous?.finishedTools == next?.finishedTools && previous?.running == next?.running) return;
      _refreshTimer?.cancel();
      _refreshTimer = Timer(_refreshDebounce, () {
        final path = ref.read(activeFilePreviewProvider)?.path;
        if (mounted && path != null) ref.invalidate(fileContentProvider(path));
      });
    });
    final preview = ref.watch(activeFilePreviewProvider);
    final path = preview?.path;
    if (preview == null || path == null) return const SizedBox.shrink();
    final async = ref.watch(fileContentProvider(path));
    // 刷新期间保留旧内容；失败且没有旧内容才显示错误（Riverpod 3 失败态是带 error 的 loading，不走 when）
    final content = async.value;
    final error = content == null ? async.error : null;
    return Material(
      color: Theme.of(context).colorScheme.surface,
      child: content != null
          ? FilePreviewBody(key: ValueKey(path), content: content, source: preview.source)
          : _Message(
              text: error == null ? '加载中…' : (error is ApiException ? error.message : '读取文件失败'),
              onRetry: error == null ? null : () => ref.invalidate(fileContentProvider(path)),
            ),
    );
  }
}

class FilePreviewBody extends ConsumerWidget {
  const FilePreviewBody({required this.content, required this.source, super.key});

  final FileContent content;
  // markdown 显示源码而非渲染结果
  final bool source;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final name = baseName(content.path);
    return Column(
      children: [
        if (content case TextFileContent(:final truncated) when truncated) const TruncatedNotice(),
        Expanded(
          child: switch (content) {
            TextFileContent(:final text) =>
              isMarkdownFile(name) && !source
                  ? MarkdownFileView(
                      content: text,
                      resolveImage: (url) => fileImageUrl(content.directory, url, scope: ref.watch(fsScopeProvider)),
                    )
                  : SourceFileView(content: text, name: name),
            ImageFileContent(:final path) => ImageFileView(path: path),
            final UnsupportedFileContent unsupported => UnsupportedFileView(content: unsupported),
          },
        ),
      ],
    );
  }
}

class _Message extends StatelessWidget {
  const _Message({required this.text, this.onRetry});

  final String text;
  final VoidCallback? onRetry;

  @override
  Widget build(BuildContext context) {
    final onRetry = this.onRetry;
    return Center(
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(text, style: TextStyle(fontSize: 13, color: Theme.of(context).colorScheme.onSurfaceVariant)),
          if (onRetry != null)
            TextButton(
              onPressed: onRetry,
              style: TextButton.styleFrom(visualDensity: VisualDensity.compact),
              child: const Text('重试'),
            ),
        ],
      ),
    );
  }
}
