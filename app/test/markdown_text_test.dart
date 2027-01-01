import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:fleet/ui/common/code_block.dart';
import 'package:fleet/ui/common/copy_button.dart';
import 'package:fleet/ui/common/markdown_text.dart';

Widget _host(Widget child) => MaterialApp(
  home: Scaffold(body: SingleChildScrollView(child: child)),
);

void main() {
  test('isOpenableLink 只放行 http/https/mailto', () {
    expect(isOpenableLink('https://example.com'), isTrue);
    expect(isOpenableLink('mailto:a@b.c'), isTrue);
    expect(isOpenableLink('javascript:alert(1)'), isFalse);
    expect(isOpenableLink('data:text/html,x'), isFalse);
    expect(isOpenableLink('file:///etc/passwd'), isFalse);
  });

  testWidgets('围栏代码渲染为 CodeBlock，语言标签透传', (tester) async {
    await tester.pumpWidget(_host(const MarkdownText('说明\n\n```dart\nfinal a = 1;\n```\n')));
    expect(find.byType(CodeBlock), findsOneWidget);
    expect(find.text('dart'), findsOneWidget);
  });

  testWidgets('超长文本回退纯文本，不走 markdown 解析', (tester) async {
    await tester.pumpWidget(_host(MarkdownText('a' * (plainTextCharLimit + 1))));
    expect(find.byType(SelectableText), findsOneWidget);
    expect(find.byType(CodeBlock), findsNothing);
  });

  testWidgets('复制按钮写入剪贴板并在 1.2s 后复位', (tester) async {
    final copied = <String>[];
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'Clipboard.setData') copied.add((call.arguments as Map<Object?, Object?>)['text']! as String);
      return null;
    });
    addTearDown(() => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, null));

    await tester.pumpWidget(_host(const MarkdownText('```dart\nfinal a = 1;\n```')));
    await tester.tap(find.byType(CopyButton));
    await tester.pump();
    expect(copied, ['final a = 1;']);
    expect(find.byTooltip('已复制'), findsOneWidget);

    await tester.pump(const Duration(milliseconds: 1300));
    expect(find.byTooltip('已复制'), findsNothing);
  });
}
