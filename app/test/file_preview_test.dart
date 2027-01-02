import 'package:fleet/client/api.dart';
import 'package:fleet/client/dto_file_tree.dart';
import 'package:fleet/state/file_preview.dart';
import 'package:fleet/state/session_workspace.dart';
import 'package:fleet/ui/agents/files/file_preview_pane.dart';
import 'package:fleet/ui/agents/files/file_preview_strip.dart';
import 'package:fleet/ui/agents/files/file_preview_views.dart';
import 'package:fleet/ui/common/code_lines.dart';
import 'package:fleet/ui/common/code_view.dart';
import 'package:fleet/ui/common/highlight_lang.dart';
import 'package:fleet/ui/common/markdown_text.dart';
import 'package:fleet/ui/theme/fleet_theme.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

TextFileContent _text(String path, String text, {bool truncated = false}) {
  final name = path.substring(path.lastIndexOf('/') + 1);
  return TextFileContent(
    path: path,
    name: name,
    size: text.length,
    mtime: 1_700_000_000_000,
    text: text,
    truncated: truncated,
  );
}

class _Session extends Notifier<SessionWorkspace?> {
  @override
  SessionWorkspace? build() => (path: '/w', finishedTools: 0, running: false);

  void update(SessionWorkspace? next) => state = next;
}

final _sessionProvider = NotifierProvider<_Session, SessionWorkspace?>(_Session.new);

class _Host extends StatelessWidget {
  const _Host();

  @override
  Widget build(BuildContext context) => const Column(
    children: [
      SizedBox(height: 36, child: FilePreviewStrip()),
      Expanded(child: FilePreviewPane()),
    ],
  );
}

Future<ProviderContainer> _pump(
  WidgetTester tester, {
  required Future<FileContent> Function(String path) read,
  List<String>? reads,
}) async {
  tester.view.physicalSize = const Size(900, 700);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  await tester.pumpWidget(
    ProviderScope(
      key: UniqueKey(),
      overrides: [
        sessionWorkspaceProvider.overrideWith((ref) => ref.watch(_sessionProvider)),
        fileContentProvider.overrideWith((ref, path) {
          reads?.add(path);
          return read(path);
        }),
      ],
      child: MaterialApp(
        theme: fleetTheme(),
        home: const Scaffold(body: _Host()),
      ),
    ),
  );
  await tester.pump();
  return ProviderScope.containerOf(tester.element(find.byType(_Host)));
}

Future<void> _open(WidgetTester tester, ProviderContainer container, String path, {String workspace = '/w'}) async {
  container.read(filePreviewProvider.notifier).open(workspacePath: workspace, path: path);
  await tester.pump();
  await tester.pump();
}

void main() {
  group('路径与语言工具', () {
    test('fileImageUrl 只解析相对地址为同源工作区图片接口', () {
      expect(
        fileImageUrl('/w/docs', 'img/a.png'),
        '/api/agents/fs/file?path=${Uri.encodeQueryComponent('/w/docs/img/a.png')}',
      );
      expect(
        fileImageUrl('/w/docs', '../a%20b.png'),
        '/api/agents/fs/file?path=${Uri.encodeQueryComponent('/w/a b.png')}',
      );
      expect(fileImageUrl('/w', 'https://example.com/a.png'), isNull);
      expect(fileImageUrl('/w', '/abs/a.png'), isNull);
      expect(fileImageUrl('/w', 'data:image/png;base64,AA'), isNull);
    });

    test('languageForFile 按扩展名与文件名映射高亮语言', () {
      expect(languageForFile('main.dart'), 'dart');
      expect(languageForFile('App.TSX'), 'typescript');
      // re_highlight 的 markdown 语言自带别名 md，resolveLanguage 保留归一后的别名
      expect(languageForFile('notes.md'), 'md');
      expect(languageForFile('Cargo.toml'), 'ini');
      expect(languageForFile('Dockerfile'), 'dockerfile');
      expect(languageForFile('app.Dockerfile'), 'dockerfile');
      expect(languageForFile('.env'), 'ini');
      expect(languageForFile('Makefile'), isNull);
      expect(languageForFile('data.unknownext'), isNull);
    });

    test('codeLines：整篇高亮后按行切开，空行保留；超限退回无样式单片段', () {
      final lines = codeLines('final a = 1;\n\nfinal b = 2;\n', 'dart', brightness: Brightness.dark);
      expect(lines, hasLength(4));
      expect(lines[1], isEmpty);
      expect(lines[3], isEmpty);
      expect(lines[0].map((span) => span.text).join(), 'final a = 1;');
      expect(lines[0].any((span) => span.style?.color != null), isTrue);

      final huge = codeLines('a' * (highlightCharLimit + 1), 'dart', brightness: Brightness.dark);
      expect(huge, hasLength(1));
      expect(huge.single.single.style, isNull);
    });
  });

  testWidgets('CodeView：带行号逐行渲染，空行占位不塌行', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: fleetTheme(),
        home: const Scaffold(
          body: SizedBox(height: 500, child: CodeView(code: 'a\n\nb\n', language: null)),
        ),
      ),
    );
    expect(find.text('1'), findsOneWidget);
    expect(find.text('2'), findsOneWidget);
    expect(find.text('3'), findsOneWidget);
    expect(find.text('4'), findsOneWidget);
    expect(find.text('a', findRichText: true), findsOneWidget);
    expect(find.text('b', findRichText: true), findsOneWidget);
  });

  group('FilePreviewBody', () {
    // FilePreviewBody 读文件归属（fsScopeProvider），需要 ProviderScope
    Future<void> pumpBody(WidgetTester tester, FileContent content, {bool source = false}) => tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          theme: fleetTheme(),
          home: Scaffold(
            body: FilePreviewBody(content: content, source: source),
          ),
        ),
      ),
    );

    testWidgets('markdown 默认渲染视图，相对图片经 resolveImage 换成同源地址，外链不给', (tester) async {
      await pumpBody(
        tester,
        _text('/w/docs/notes.md', '# 标题\n\n正文\n\n![图](img/a.png)\n\n![外链](https://example.com/a.png)\n'),
      );
      final markdown = tester.widget<MarkdownText>(find.byType(MarkdownText));
      expect(markdown.resolveImage!('img/a.png'), startsWith('/api/agents/fs/file?path='));
      expect(markdown.resolveImage!('https://example.com/a.png'), isNull);
      expect(find.byType(CodeView), findsNothing);
    });

    testWidgets('markdown 切源码走代码视图；非 markdown 文本直接代码视图；空文件提示', (tester) async {
      await pumpBody(tester, _text('/w/docs/notes.md', '# 标题'), source: true);
      expect(find.byType(CodeView), findsOneWidget);
      expect(find.byType(MarkdownText), findsNothing);

      await pumpBody(tester, _text('/w/main.dart', 'void main() {}'));
      expect(find.byType(CodeView), findsOneWidget);
      expect(tester.widget<CodeView>(find.byType(CodeView)).language, 'dart');

      await pumpBody(tester, _text('/w/empty.txt', ''));
      expect(find.text('空文件'), findsOneWidget);
    });

    testWidgets('截断给顶部提示；图片走图片视图；不支持的两种原因各有文案', (tester) async {
      await pumpBody(tester, _text('/w/big.txt', 'x' * 10, truncated: true));
      expect(find.text('文件较大，仅显示开头部分'), findsOneWidget);

      await pumpBody(tester, const ImageFileContent(path: '/w/a.png', name: 'a.png', size: 100, mtime: 0));
      expect(find.byType(ImageFileView), findsOneWidget);

      await pumpBody(
        tester,
        const UnsupportedFileContent(path: '/w/bin', name: 'bin', size: 2048, mtime: 0, reason: 'binary'),
      );
      expect(find.text('二进制文件，无法预览'), findsOneWidget);
      expect(find.text('2.0 KB · bin'), findsOneWidget);

      await pumpBody(
        tester,
        const UnsupportedFileContent(path: '/w/gbk.txt', name: 'gbk.txt', size: 10, mtime: 0, reason: 'not-utf8'),
      );
      expect(find.text('不是 UTF-8 文本，无法预览'), findsOneWidget);
    });
  });

  group('预览列 + 标题栏文件段', () {
    testWidgets('打开 markdown：文件胶囊、复制全文与源码/预览切换；切源码改走代码视图；关闭后预览收起', (tester) async {
      final container = await _pump(tester, read: (path) async => _text(path, '# 标题\n\n正文'));
      await _open(tester, container, '/w/docs/notes.md');

      expect(
        find.descendant(of: find.byKey(const Key('file-preview-title')), matching: find.text('notes.md')),
        findsOneWidget,
      );
      expect(find.byTooltip('复制全文'), findsOneWidget);
      expect(find.text('源码'), findsOneWidget);
      expect(find.text('预览'), findsOneWidget);
      expect(find.byType(MarkdownText), findsOneWidget);

      await tester.tap(find.text('源码'));
      await tester.pump();
      expect(container.read(filePreviewProvider).source, isTrue);
      expect(find.byType(CodeView), findsOneWidget);
      expect(find.byType(MarkdownText), findsNothing);

      await tester.tap(find.text('预览'));
      await tester.pump();
      expect(find.byType(MarkdownText), findsOneWidget);

      await tester.tap(find.byTooltip('关闭预览'));
      await tester.pump();
      expect(container.read(filePreviewProvider).path, isNull);
      expect(find.byKey(const Key('file-preview-title')), findsNothing);
      expect(find.byType(MarkdownText), findsNothing);
    });

    testWidgets('图片与非 markdown 文本：无源码/预览切换，图片也没有复制全文', (tester) async {
      final container = await _pump(
        tester,
        read: (path) async => path.endsWith('.png')
            ? const ImageFileContent(path: '/w/pic.png', name: 'pic.png', size: 10, mtime: 0)
            : _text(path, 'void main() {}'),
      );
      await _open(tester, container, '/w/pic.png');
      expect(find.byType(ImageFileView), findsOneWidget);
      expect(find.text('源码'), findsNothing);
      expect(find.byTooltip('复制全文'), findsNothing);

      await _open(tester, container, '/w/main.dart');
      expect(find.byType(CodeView), findsOneWidget);
      expect(find.text('源码'), findsNothing);
      expect(find.byTooltip('复制全文'), findsOneWidget);
    });

    testWidgets('读取失败显示原因与重试，重试后恢复；加载中显示占位', (tester) async {
      var fail = true;
      final container = await _pump(
        tester,
        read: (path) async {
          if (fail) throw const ApiException(404, '文件不存在');
          return _text(path, 'ok');
        },
      );
      await _open(tester, container, '/w/a.txt');
      expect(find.text('文件不存在'), findsOneWidget);
      expect(find.text('重试'), findsOneWidget);

      fail = false;
      await tester.tap(find.text('重试'));
      await tester.pump();
      await tester.pump();
      expect(find.byType(CodeView), findsOneWidget);
      expect(find.text('文件不存在'), findsNothing);
    });

    testWidgets('切到别的机器人目录：预览收起（字段仍在）；回来后恢复', (tester) async {
      final container = await _pump(tester, read: (path) async => _text(path, '# 标题'));
      await _open(tester, container, '/w/notes.md');
      expect(find.byType(MarkdownText), findsOneWidget);

      container.read(_sessionProvider.notifier).update((path: '/other', finishedTools: 0, running: false));
      await tester.pump();
      expect(find.byKey(const Key('file-preview-title')), findsNothing);
      expect(find.byType(MarkdownText), findsNothing);
      expect(container.read(filePreviewProvider).path, '/w/notes.md');

      container.read(_sessionProvider.notifier).update((path: '/w', finishedTools: 0, running: false));
      await tester.pump();
      await tester.pump();
      expect(find.byType(MarkdownText), findsOneWidget);
    });

    testWidgets('工具收尾（finishedTools 变化）防抖后重读文件内容', (tester) async {
      final reads = <String>[];
      final container = await _pump(tester, reads: reads, read: (path) async => _text(path, 'v${reads.length}'));
      await _open(tester, container, '/w/a.txt');
      expect(reads, ['/w/a.txt']);
      expect(find.text('v1', findRichText: true), findsOneWidget);

      container.read(_sessionProvider.notifier).update((path: '/w', finishedTools: 1, running: false));
      await tester.pump(const Duration(milliseconds: 100));
      expect(reads, ['/w/a.txt']);
      await tester.pump(const Duration(milliseconds: 100));
      await tester.pump();
      expect(reads, ['/w/a.txt', '/w/a.txt']);
      expect(find.text('v2', findRichText: true), findsOneWidget);
    });

    testWidgets('改名与删除同步预览：目录改名预览路径跟着换前缀，删除所在目录预览关闭', (tester) async {
      final container = await _pump(tester, read: (path) async => _text(path, 'x'));
      await _open(tester, container, '/w/docs/notes.md');
      final preview = container.read(filePreviewProvider.notifier);
      preview.renamed('/w/docs', '/w/guides');
      expect(container.read(filePreviewProvider).path, '/w/guides/notes.md');
      preview.renamed('/w/other', '/w/x');
      expect(container.read(filePreviewProvider).path, '/w/guides/notes.md');
      preview.removed('/w/guides');
      expect(container.read(filePreviewProvider).path, isNull);
    });
  });
}
