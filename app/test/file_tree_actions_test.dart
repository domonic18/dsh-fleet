import 'package:fleet/state/file_preview.dart';
import 'package:fleet/ui/agents/files/file_tree_row.dart';
import 'package:fleet/ui/common/context_menu_region.dart';
import 'package:flutter/gestures.dart' show kSecondaryButton;
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'file_tree_actions_fixture.dart';

void main() {
  testWidgets('右键目录 → 新文件：输入框插在该目录子树最前并聚焦，回车创建到目录内，目录保持展开', (tester) async {
    final fs = FakeFs();
    final container = await mountFileTreeActions(tester, fs);
    await openRowMenu(tester, 'src');
    expect(find.text('新文件'), findsOneWidget);
    expect(find.text('新建文件夹'), findsOneWidget);
    expect(find.text('重命名'), findsOneWidget);
    expect(find.text('删除'), findsOneWidget);
    expect(find.text('查看本会话改动'), findsNothing);
    await chooseMenuItem(tester, '新文件');

    expect(inlineInput, findsOneWidget);
    expect(find.text('b.ts'), findsOneWidget);
    // 插在 src 子树末尾：b.ts 之下、根目录文件之前
    final inputTop = tester.getTopLeft(inlineInput).dy;
    expect(inputTop, greaterThan(tester.getTopLeft(find.text('b.ts')).dy));
    expect(inputTop, lessThan(tester.getTopLeft(find.text('README.md')).dy));
    expect(tester.widget<TextField>(inlineField).focusNode!.hasFocus, isTrue);

    await typeAndSubmit(tester, 'hello.md');
    expect(requestBodies(fs, '/api/agents/fs/create'), [
      {'path': '/w/src/hello.md', 'kind': 'file'},
    ]);
    expect(find.text('hello.md'), findsOneWidget);
    expect(inlineInput, findsNothing);
    expect(container.read(filePreviewProvider).path, isNull);
  });

  testWidgets('空白处右键只给新建且落在根目录；新建文件夹 kind=dir', (tester) async {
    final fs = FakeFs();
    await mountFileTreeActions(tester, fs);
    await tester.tapAt(const Offset(180, 400), buttons: kSecondaryButton);
    await tester.pumpAndSettle();
    expect(find.text('新文件'), findsOneWidget);
    expect(find.text('新建文件夹'), findsOneWidget);
    expect(find.text('复制路径'), findsNothing);
    expect(find.text('重命名'), findsNothing);
    expect(find.text('删除'), findsNothing);
    await chooseMenuItem(tester, '新建文件夹');

    expect(inlineInput, findsOneWidget);
    // 根目录的新建输入框排在全部行之后
    expect(tester.getTopLeft(inlineInput).dy, greaterThan(tester.getTopLeft(find.text('.env')).dy));
    await typeAndSubmit(tester, 'docs');
    expect(requestBodies(fs, '/api/agents/fs/create'), [
      {'path': '/w/docs', 'kind': 'dir'},
    ]);
    expect(find.text('docs'), findsOneWidget);
  });

  testWidgets('行内输入框上右键：不落到空白处菜单（留给浏览器原生的粘贴菜单），输入框还在', (tester) async {
    await mountFileTreeActions(tester, FakeFs());
    await tester.tapAt(const Offset(180, 400), buttons: kSecondaryButton);
    await tester.pumpAndSettle();
    await chooseMenuItem(tester, '新文件');
    expect(inlineInput, findsOneWidget);
    await tester.tapAt(tester.getCenter(inlineInput), buttons: kSecondaryButton);
    await tester.pumpAndSettle();
    expect(find.text('新建文件夹'), findsNothing);
    expect(inlineInput, findsOneWidget);
    // 输入框上不压浏览器原生菜单；文件行上压掉（换成自己的菜单）
    expect(contextMenuHandledAt(tester.getCenter(inlineInput), 0), isFalse);
    expect(contextMenuHandledAt(tester.getCenter(find.widgetWithText(FileTreeRow, 'README.md')), 0), isTrue);
  });

  testWidgets('右键文件 → 新文件：建在它同级的父目录，输入框在父目录子树末尾', (tester) async {
    final fs = FakeFs();
    await mountFileTreeActions(tester, fs);
    await tester.tap(find.text('src'));
    await settleTree(tester);
    expect(find.text('b.ts'), findsOneWidget);
    await openRowMenu(tester, 'b.ts');
    await chooseMenuItem(tester, '新文件');
    expect(tester.getTopLeft(inlineInput).dy, greaterThan(tester.getTopLeft(find.text('b.ts')).dy));
    await typeAndSubmit(tester, 'deep.md');
    expect(requestBodies(fs, '/api/agents/fs/create'), [
      {'path': '/w/src/deep.md', 'kind': 'file'},
    ]);
  });

  testWidgets('非法名称前端拦截并提示；服务端报错把输入框连同名称还回来可改名重试', (tester) async {
    final fs = FakeFs();
    await mountFileTreeActions(tester, fs);
    await openRowMenu(tester, 'src');
    await chooseMenuItem(tester, '新文件');
    await typeAndSubmit(tester, 'bad/name');
    expect(find.text('名称不能包含 / 或控制字符'), findsOneWidget);
    expect(requestBodies(fs, '/api/agents/fs/create'), isEmpty);
    expect(inlineInput, findsOneWidget);
    expect(tester.widget<TextField>(inlineField).controller!.text, 'bad/name');

    fs.failNext = '已存在同名文件或文件夹';
    await tester.enterText(inlineField, 'ok.md');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await settleTree(tester);
    expect(find.text('已存在同名文件或文件夹'), findsOneWidget);
    expect(inlineInput, findsOneWidget);
    expect(tester.widget<TextField>(inlineField).controller!.text, 'ok.md');
    expect(tester.widget<TextField>(inlineField).focusNode!.hasFocus, isTrue);

    await typeAndSubmit(tester, 'ok.md');
    expect(find.text('ok.md'), findsOneWidget);
    expect(inlineInput, findsNothing);
  });

  testWidgets('失焦提交：改过的名字失焦即创建，没改或为空只收起输入框', (tester) async {
    final fs = FakeFs();
    await mountFileTreeActions(tester, fs);
    await openRowMenu(tester, 'src');
    await chooseMenuItem(tester, '新文件');
    await tester.enterText(inlineField, 'blur.md');
    tester.binding.focusManager.primaryFocus?.unfocus();
    await settleTree(tester);
    expect(requestBodies(fs, '/api/agents/fs/create'), [
      {'path': '/w/src/blur.md', 'kind': 'file'},
    ]);
    expect(inlineInput, findsNothing);

    await openRowMenu(tester, 'src');
    await chooseMenuItem(tester, '新文件');
    tester.binding.focusManager.primaryFocus?.unfocus();
    await settleTree(tester);
    expect(inlineInput, findsNothing);
    expect(requestBodies(fs, '/api/agents/fs/create'), hasLength(1));
  });

  testWidgets('Esc 取消输入框，不提交也不发请求', (tester) async {
    final fs = FakeFs();
    await mountFileTreeActions(tester, fs);
    await openRowMenu(tester, 'src');
    await chooseMenuItem(tester, '新文件');
    await tester.enterText(inlineField, 'nope.md');
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await settleTree(tester);
    expect(inlineInput, findsNothing);
    expect(fs.calls, isEmpty);
  });

  testWidgets('重命名：输入框占原行并预选主文件名（不含扩展名）；改名后预览路径跟着改；服务端 409 回填重试', (tester) async {
    final fs = FakeFs();
    final container = await mountFileTreeActions(tester, fs);
    container.read(filePreviewProvider.notifier).open(workspacePath: '/w', path: '/w/README.md');
    await openRowMenu(tester, 'README.md');
    await chooseMenuItem(tester, '重命名');
    // 行被输入框顶替（输入框里的文本不算行文本）
    expect(find.widgetWithText(FileTreeRow, 'README.md'), findsNothing);
    // 第二行（src 之后）：紧贴 src 行下沿（一行 26）
    expect(
      tester.getTopLeft(inlineInput).dy,
      closeTo(tester.getTopLeft(find.widgetWithText(FileTreeRow, 'src')).dy + 26, 0.01),
    );
    final controller = tester.widget<TextField>(inlineField).controller!;
    expect(controller.text, 'README.md');
    expect(controller.selection.baseOffset, 0);
    expect(controller.selection.extentOffset, 6);

    fs.failNext = '已存在同名文件或文件夹';
    await typeAndSubmit(tester, 'a.ts');
    expect(find.text('已存在同名文件或文件夹'), findsOneWidget);
    expect(inlineInput, findsOneWidget);
    expect(container.read(filePreviewProvider).path, '/w/README.md');

    await typeAndSubmit(tester, 'GUIDE.md');
    expect(requestBodies(fs, '/api/agents/fs/rename').last, {'path': '/w/README.md', 'name': 'GUIDE.md'});
    expect(find.text('GUIDE.md'), findsOneWidget);
    expect(find.text('README.md'), findsNothing);
    expect(container.read(filePreviewProvider).path, '/w/GUIDE.md');
  });

  testWidgets('改名未动就回车只收起输入框；重命名目录后展开状态跟到新路径', (tester) async {
    final fs = FakeFs();
    await mountFileTreeActions(tester, fs);
    await tester.tap(find.text('src'));
    await settleTree(tester);
    expect(find.text('b.ts'), findsOneWidget);
    await openRowMenu(tester, 'src');
    await chooseMenuItem(tester, '重命名');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await settleTree(tester);
    expect(inlineInput, findsNothing);
    expect(fs.calls, isEmpty);

    await openRowMenu(tester, 'src');
    await chooseMenuItem(tester, '重命名');
    await typeAndSubmit(tester, 'lib');
    expect(requestBodies(fs, '/api/agents/fs/rename').single, {'path': '/w/src', 'name': 'lib'});
    expect(find.text('lib'), findsOneWidget);
    expect(find.text('src'), findsNothing);
    // 展开状态跟着改名迁走，新路径下的子项直接可见
    expect(find.text('b.ts'), findsOneWidget);
  });

  testWidgets('删除：不弹确认直接移入回收站并给撤销窗，预览一并关闭；点撤销按凭证恢复', (tester) async {
    final fs = FakeFs();
    final container = await mountFileTreeActions(tester, fs);
    container.read(filePreviewProvider.notifier).open(workspacePath: '/w', path: '/w/a.ts');
    await openRowMenu(tester, 'a.ts');
    await chooseMenuItem(tester, '删除');
    expect(find.byType(AlertDialog), findsNothing);
    expect(requestBodies(fs, '/api/agents/fs/delete'), [
      {'path': '/w/a.ts'},
    ]);
    expect(find.text('a.ts'), findsNothing);
    expect(container.read(filePreviewProvider).path, isNull);
    expect(find.text('已删除 a.ts'), findsOneWidget);

    await tester.tap(find.text('撤销'));
    await tester.pumpAndSettle();
    expect(requestBodies(fs, '/api/agents/fs/restore'), [
      {'token': 't-1'},
    ]);
    expect(find.text('a.ts'), findsOneWidget);
  });

  testWidgets('复制路径（绝对）与复制相对路径：写剪贴板并提示', (tester) async {
    final fs = FakeFs();
    final copied = <String>[];
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'Clipboard.setData') copied.add((call.arguments as Map)['text'] as String);
      return null;
    });
    addTearDown(() => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, null));
    await mountFileTreeActions(tester, fs);

    await openRowMenu(tester, 'README.md');
    await chooseMenuItem(tester, '复制路径');
    expect(copied, ['/w/README.md']);
    expect(find.text('已复制路径'), findsOneWidget);

    await openRowMenu(tester, 'README.md');
    await chooseMenuItem(tester, '复制相对路径');
    expect(copied, ['/w/README.md', 'README.md']);
    expect(find.text('已复制相对路径'), findsOneWidget);

    // 目录也能复制
    await openRowMenu(tester, 'src');
    await chooseMenuItem(tester, '复制相对路径');
    expect(copied.last, 'src');
  });
}
