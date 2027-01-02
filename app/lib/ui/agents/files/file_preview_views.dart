import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../client/api.dart';
import '../../../client/dto_file_tree.dart';
import '../../../client/fs_api.dart';
import '../../../state/file_tree.dart';
import '../../common/code_view.dart';
import '../../common/format.dart';
import '../../common/highlight_lang.dart';
import '../../common/markdown_text.dart';

const _readingWidth = 800.0;

/// markdown 渲染视图：相对图片地址按调用方给的解析器换成可加载的 URL
class MarkdownFileView extends StatelessWidget {
  const MarkdownFileView({required this.content, this.resolveImage, super.key});

  final String content;
  final String? Function(String url)? resolveImage;

  @override
  Widget build(BuildContext context) {
    return SingleChildScrollView(
      child: Align(
        alignment: Alignment.topCenter,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: _readingWidth),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(28, 18, 28, 48),
            child: MarkdownText(content, resolveImage: resolveImage),
          ),
        ),
      ),
    );
  }
}

class ImageFileView extends ConsumerWidget {
  const ImageFileView({required this.path, super.key});

  final String path;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return InteractiveViewer(
      maxScale: 8,
      child: SizedBox.expand(
        child: Image.network(
          fileUrl(path, scope: ref.watch(fsScopeProvider)),
          headers: apiImageHeaders(),
          fit: BoxFit.contain,
          errorBuilder: (context, error, stackTrace) => const Center(child: Text('图片无法显示')),
        ),
      ),
    );
  }
}

class UnsupportedFileView extends StatelessWidget {
  const UnsupportedFileView({required this.content, super.key});

  final UnsupportedFileContent content;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(Icons.insert_drive_file_outlined, size: 28, color: scheme.onSurfaceVariant),
          const SizedBox(height: 10),
          Text(
            content.reason == 'not-utf8' ? '不是 UTF-8 文本，无法预览' : '二进制文件，无法预览',
            style: TextStyle(fontSize: 13, color: scheme.onSurface),
          ),
          const SizedBox(height: 4),
          Text(
            '${formatByteSize(content.size)} · ${content.name}',
            style: TextStyle(fontSize: 12, color: scheme.onSurfaceVariant),
          ),
        ],
      ),
    );
  }
}

/// 顶部提示条：文件超出预览上限只显示了开头
class TruncatedNotice extends StatelessWidget {
  const TruncatedNotice({super.key});

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
      child: Row(
        children: [
          Icon(Icons.info_outline, size: 14, color: scheme.onSurfaceVariant),
          const SizedBox(width: 8),
          Expanded(
            child: Text('文件较大，仅显示开头部分', style: TextStyle(fontSize: 12, color: scheme.onSurfaceVariant)),
          ),
        ],
      ),
    );
  }
}

/// 文本文件的代码视图；md 源码按 markdown 语法高亮
class SourceFileView extends StatelessWidget {
  const SourceFileView({required this.content, required this.name, super.key});

  final String content;
  final String name;

  @override
  Widget build(BuildContext context) {
    if (content.isEmpty) {
      return const Center(child: Text('空文件'));
    }
    return CodeView(code: content, language: languageForFile(name));
  }
}
