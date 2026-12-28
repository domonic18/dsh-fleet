import 'package:gpt_markdown/gpt_markdown.dart';
import 'package:material_ui/material_ui.dart';

// gpt_markdown 默认从 ThemeData.dark() 派生样式，与我们的色板无关：注册为 ThemeExtension 才会生效
GptMarkdownThemeData buildMarkdownTheme(ColorScheme scheme) => GptMarkdownThemeData(
  brightness: scheme.brightness,
  linkColor: scheme.primary,
  styleSheet: GptMarkdownStyleSheet(
    table: TableStyle(
      borderColor: scheme.outlineVariant,
      headerBackground: scheme.surfaceContainerHigh,
      headerTextStyle: TextStyle(fontWeight: FontWeight.w600, color: scheme.onSurface),
      borderRadius: const Radius.circular(8),
      cellPadding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
    ),
    inlineCode: InlineCodeStyle(
      fontFamily: 'monospace',
      fontSizeFactor: 0.9,
      backgroundColor: scheme.surfaceContainerHigh,
      borderColor: scheme.outlineVariant,
      borderWidth: 1,
      borderRadius: const Radius.circular(4),
      padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 1),
    ),
    hr: HrStyle(color: scheme.outlineVariant, thickness: 1),
    blockQuote: BlockQuoteStyle(
      barColor: scheme.outline,
      backgroundColor: scheme.surfaceContainerLow,
      textStyle: TextStyle(color: scheme.onSurfaceVariant),
    ),
  ),
);
