import 'package:fleet/client/api.dart';
import 'package:fleet/client/dto_file_tree.dart';
import 'package:fleet/state/file_ops.dart';
import 'package:fleet/state/file_tree.dart';
import 'package:fleet/ui/agents/files/file_tree_tab.dart';
import 'package:fleet/ui/theme/fleet_theme.dart';
import 'package:flutter/gestures.dart' show kSecondaryButton;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

String _name(String path) => path.substring(path.lastIndexOf('/') + 1);
FileTreeEntry _dir(String path) => FileTreeEntry(name: _name(path), path: path, kind: 'dir');
FileTreeEntry _file(String path) =>
    FileTreeEntry(name: _name(path), path: path, kind: 'file', size: 5, mtime: 1_700_000_000_000);

/// 假文件系统 + 假 fs 接口：目录表按目录路径存条目，增删改直接改内存，供树刷新后看到结果
class FakeFs {
  final dirs = <String, List<FileTreeEntry>>{
    '/w': [_dir('/w/src'), _file('/w/README.md'), _file('/w/a.ts'), _file('/w/.env')],
    '/w/src': [_file('/w/src/b.ts')],
  };
  final calls = <({String route, Map<String, dynamic> body})>[];
  final _trash = <String, String>{};
  int _seq = 0;
  String? failNext;

  Future<FileTreeListing> tree(String path) async {
    final entries = dirs[path];
    if (entries == null) throw const ApiException(400, '路径不存在或无法访问');
    return FileTreeListing(path: path, entries: List.of(entries), truncated: false);
  }

  Future<GitStatusDto> status(String path) async => const GitRepository(root: '/w', entries: [], truncated: false);

  Future<Map<String, dynamic>> post(String path, Map<String, dynamic> body) async {
    calls.add((route: path, body: body));
    final failure = failNext;
    if (failure != null) {
      failNext = null;
      throw ApiException(409, failure);
    }
    switch (path) {
      case '/api/agents/fs/create':
        final target = body['path'] as String;
        dirs.putIfAbsent(parentDir(target), () => []).add(body['kind'] == 'dir' ? _dir(target) : _file(target));
        return {'ok': true, 'path': target};
      case '/api/agents/fs/rename':
        final from = body['path'] as String;
        final to = '${parentDir(from)}/${body['name']}';
        _move(from, to);
        return {'ok': true, 'path': to};
      case '/api/agents/fs/delete':
        final target = body['path'] as String;
        _remove(target);
        final token = 't-${++_seq}';
        _trash[token] = target;
        return {'ok': true, 'token': token, 'path': target};
      case '/api/agents/fs/restore':
        final target = _trash.remove(body['token'])!;
        dirs.putIfAbsent(parentDir(target), () => []).add(_file(target));
        return {'ok': true, 'path': target};
    }
    throw StateError('unexpected route $path');
  }

  FileTreeEntry _retarget(FileTreeEntry entry, String from, String to) {
    if (entry.path != from && !entry.path.startsWith('$from/')) return entry;
    final path = '$to${entry.path.substring(from.length)}';
    return FileTreeEntry(name: _name(path), path: path, kind: entry.kind, size: entry.size, mtime: entry.mtime);
  }

  void _move(String from, String to) {
    final parent = dirs[parentDir(from)];
    final index = parent?.indexWhere((entry) => entry.path == from) ?? -1;
    if (index >= 0) parent![index] = _retarget(parent[index], from, to);
    final moved = <String, List<FileTreeEntry>>{};
    for (final key in dirs.keys.where((k) => k == from || k.startsWith('$from/')).toList()) {
      moved['$to${key.substring(from.length)}'] = [for (final entry in dirs.remove(key)!) _retarget(entry, from, to)];
    }
    dirs.addAll(moved);
  }

  void _remove(String target) {
    for (final key in dirs.keys.where((k) => k == target || k.startsWith('$target/')).toList()) {
      dirs.remove(key);
    }
    dirs[parentDir(target)]?.removeWhere((entry) => entry.path == target);
  }
}

Future<void> settleTree(WidgetTester tester) async {
  for (var i = 0; i < 4; i++) {
    await tester.pump();
  }
}

Future<ProviderContainer> mountFileTreeActions(WidgetTester tester, FakeFs fs) async {
  tester.view.physicalSize = const Size(800, 600);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  await tester.pumpWidget(
    ProviderScope(
      key: UniqueKey(),
      overrides: [
        fileTreeProvider.overrideWith((ref, path) => fs.tree(path)),
        gitStatusProvider.overrideWith((ref, path) => fs.status(path)),
        fileOpsProvider.overrideWith((ref) => FileOps(ref, post: fs.post)),
      ],
      child: MaterialApp(
        theme: fleetTheme(),
        home: Scaffold(
          body: Align(
            alignment: Alignment.topLeft,
            child: SizedBox(
              width: 360,
              height: 600,
              child: const FileTreeTab(rootPath: '/w', diffs: [], finishedTools: 0, running: false),
            ),
          ),
        ),
      ),
    ),
  );
  await settleTree(tester);
  return ProviderScope.containerOf(tester.element(find.byType(FileTreeTab)));
}

Future<void> openRowMenu(WidgetTester tester, String rowText) async {
  await tester.tap(find.text(rowText), buttons: kSecondaryButton);
  await tester.pumpAndSettle();
}

Future<void> chooseMenuItem(WidgetTester tester, String item) async {
  await tester.tap(find.text(item));
  await tester.pumpAndSettle();
}

Future<void> typeAndSubmit(WidgetTester tester, String text) async {
  await tester.enterText(inlineField, text);
  await tester.testTextInput.receiveAction(TextInputAction.done);
  await settleTree(tester);
}

Finder get inlineInput => find.byKey(const Key('file-tree-inline-input'));

// 树里还有过滤框也是 TextField：行内输入按 key 找
Finder get inlineField => find.descendant(of: inlineInput, matching: find.byType(TextField));

List<Map<String, dynamic>> requestBodies(FakeFs fs, String route) => [
  for (final call in fs.calls)
    if (call.route == route) call.body,
];
