import 'dart:ui' show SemanticsAction;

import 'package:fleet/ui/common/segmented_pill.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  testWidgets('分段胶囊：等宽分段，点选回调值，不可点时不回调', (tester) async {
    final semantics = tester.ensureSemantics();
    String? picked;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SizedBox(
            width: 300,
            child: SegmentedPill<String>(
              segments: const [PillSegment('', '默认'), PillSegment('low', '低'), PillSegment('high', '高')],
              selected: 'low',
              onChanged: (value) => picked = value,
            ),
          ),
        ),
      ),
    );
    expect(find.text('默认'), findsOneWidget);
    expect(find.text('低'), findsOneWidget);
    expect(find.text('高'), findsOneWidget);
    // 语义节点自己带 tap 动作（excludeSemantics 下里面的手势不会自动上提）
    expect(tester.getSemantics(find.text('高')).getSemanticsData().hasAction(SemanticsAction.tap), isTrue);
    await tester.tap(find.text('高'));
    expect(picked, 'high');
    await tester.tap(find.text('默认'));
    expect(picked, '');
    semantics.dispose();

    picked = null;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SizedBox(
            width: 300,
            child: SegmentedPill<String>(
              segments: const [PillSegment('a', '甲'), PillSegment('b', '乙')],
              selected: 'a',
              onChanged: null,
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('乙'));
    expect(picked, isNull);
  });
}
