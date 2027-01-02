import 'package:fleet/ui/common/field_focus.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

// 焦点一变就重建，记下每一帧的 build 看到的焦点
class _FocusLog extends StatelessWidget {
  const _FocusLog({required this.node, required this.frames});

  final FocusNode node;
  final List<bool> frames;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: node,
    builder: (context, _) {
      frames.add(node.hasFocus);
      return const SizedBox.shrink();
    },
  );
}

Widget _host(FocusNode node, List<bool> frames) => MaterialApp(
  home: Scaffold(
    body: Column(
      children: [
        TextField(focusNode: node),
        _FocusLog(node: node, frames: frames),
      ],
    ),
  ),
);

void main() {
  testWidgets('失焦一帧后再聚焦：两帧里先后是未聚焦、已聚焦', (tester) async {
    final node = FocusNode();
    addTearDown(node.dispose);
    final frames = <bool>[];
    await tester.pumpWidget(_host(node, frames));
    node.requestFocus();
    await tester.pump();
    expect(node.hasFocus, isTrue);
    frames.clear();

    resyncFieldFocus(node);
    await tester.pump();
    expect(frames, [false], reason: '第一帧必须以未聚焦的状态交给引擎');
    await tester.pump();
    expect(frames.last, isTrue, reason: '下一帧重新聚焦，引擎才重新激活输入框');
  });

  testWidgets('本来就没有焦点时不动作', (tester) async {
    final node = FocusNode();
    addTearDown(node.dispose);
    final frames = <bool>[];
    await tester.pumpWidget(_host(node, frames));
    frames.clear();

    resyncFieldFocus(node);
    await tester.pump();
    await tester.pump();

    expect(node.hasFocus, isFalse);
    expect(frames, isEmpty);
  });
}
