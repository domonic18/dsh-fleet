import 'package:gpt_markdown/gpt_markdown.dart';
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../client/api.dart';
import 'code_block.dart';

// 超长文本整体重解析会卡 UI，超出按纯文本渲染
const int plainTextCharLimit = 50000;

final _allowedLink = RegExp(r'^(https?|mailto):', caseSensitive: false);

/// 只放行 http/https/mailto，挡掉 javascript:/data: 等协议
bool isOpenableLink(String url) => _allowedLink.hasMatch(url.trim());

class MarkdownText extends StatelessWidget {
  const MarkdownText(this.text, {this.streaming = false, this.resolveImage, super.key});

  final String text;
  final bool streaming;

  /// 图片地址 → 可加载的 URL（如解析到同源的工作区图片）；返回 null 仍显示占位
  final String? Function(String url)? resolveImage;

  Future<void> _openLink(String url) async {
    if (!isOpenableLink(url)) return;
    final uri = Uri.tryParse(url.trim());
    if (uri == null) return;
    try {
      await launchUrl(uri, mode: LaunchMode.externalApplication);
    } catch (_) {
      // 打不开外链不打断阅读
    }
  }

  @override
  Widget build(BuildContext context) {
    if (text.length > plainTextCharLimit) return SelectableText(text);
    final scheme = Theme.of(context).colorScheme;
    Widget placeholder() => Text(
      '（图片未显示）',
      style: TextStyle(fontSize: 12, fontStyle: FontStyle.italic, color: scheme.outline),
    );
    return SelectionArea(
      child: GptMarkdown(
        text,
        style: TextStyle(fontSize: 14, height: 1.5, color: scheme.onSurface),
        isStreaming: streaming,
        html: false,
        codeBuilder: (context, name, code, closed) => CodeBlock(code, language: name, closed: closed),
        // 图片只走调用方解析出的地址（附件、工作区文件）；markdown 里直接写的外链不拉
        imageBuilder: (context, url, width, height) {
          final src = resolveImage?.call(url);
          if (src == null) return placeholder();
          return Image.network(
            src,
            headers: apiImageHeaders(),
            errorBuilder: (context, error, stackTrace) => placeholder(),
          );
        },
        onLinkTap: (url, _) => _openLink(url),
      ),
    );
  }
}
