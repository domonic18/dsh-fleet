import 'package:fleet/client/api.dart';
import 'package:fleet/state/drafts.dart';
import 'package:fleet/ui/agents/session_scaffold.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

class _Host extends ConsumerStatefulWidget {
  // 与应用一致按会话 id 换 key：切会话即换 State（输入框控制器随会话）
  const _Host({required this.id, required this.onSend, super.key});

  final String id;
  final Future<void> Function() onSend;

  @override
  ConsumerState<_Host> createState() => _HostState();
}

class _HostState extends ConsumerState<_Host> with SessionInput {
  @override
  void initState() {
    super.initState();
    bindDraft(widget.id);
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    body: Column(
      children: [
        TextField(controller: inputController),
        TextButton(onPressed: () => send(widget.onSend), child: const Text('发送')),
      ],
    ),
  );
}

void main() {
  test('DraftsController：写入、覆盖、清空即丢弃', () {
    final container = ProviderContainer();
    addTearDown(container.dispose);
    final drafts = container.read(draftsProvider.notifier);
    drafts.set('a', '未发送');
    drafts.set('b', '另一个');
    expect(container.read(draftsProvider), {'a': '未发送', 'b': '另一个'});
    drafts.set('a', '改过');
    expect(container.read(draftsProvider)['a'], '改过');
    drafts.set('a', '');
    drafts.discard('不存在');
    expect(container.read(draftsProvider), {'b': '另一个'});
  });

  testWidgets('草稿按会话留着：切走再回来文字还在，发送后丢弃', (tester) async {
    var sent = 0;
    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          home: _Host(
            key: const ValueKey('a'),
            id: 'a',
            onSend: () async {
              sent++;
            },
          ),
        ),
      ),
    );
    await tester.enterText(find.byType(TextField), '未发送的文字');
    await tester.pump();

    // 切到另一个会话：输入框是空的
    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          home: _Host(
            key: const ValueKey('b'),
            id: 'b',
            onSend: () async {
              sent++;
            },
          ),
        ),
      ),
    );
    expect(tester.widget<TextField>(find.byType(TextField)).controller?.text, '');

    // 切回来：草稿还在
    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          home: _Host(
            key: const ValueKey('a'),
            id: 'a',
            onSend: () async {
              sent++;
            },
          ),
        ),
      ),
    );
    expect(tester.widget<TextField>(find.byType(TextField)).controller?.text, '未发送的文字');

    // 发送：清框并丢弃草稿
    await tester.tap(find.text('发送'));
    await tester.pump();
    expect(sent, 1);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          home: _Host(
            key: const ValueKey('a'),
            id: 'a',
            onSend: () async {
              sent++;
            },
          ),
        ),
      ),
    );
    expect(tester.widget<TextField>(find.byType(TextField)).controller?.text, '');
  });

  testWidgets('发送失败：文字还回输入框，草稿留着', (tester) async {
    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          home: _Host(
            key: const ValueKey('a'),
            id: 'a',
            onSend: () async => throw const ApiException(409, 'Agent 不可用'),
          ),
        ),
      ),
    );
    await tester.enterText(find.byType(TextField), '没发出去的话');
    await tester.tap(find.text('发送'));
    await tester.pump();
    expect(tester.widget<TextField>(find.byType(TextField)).controller?.text, '没发出去的话');
    // 切走再回来还在（同一容器内换 key）
    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          home: _Host(key: const ValueKey('b'), id: 'b', onSend: () async {}),
        ),
      ),
    );
    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          home: _Host(key: const ValueKey('a'), id: 'a', onSend: () async {}),
        ),
      ),
    );
    expect(tester.widget<TextField>(find.byType(TextField)).controller?.text, '没发出去的话');
  });
}
