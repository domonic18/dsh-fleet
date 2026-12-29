import 'package:fleet/ui/common/notices.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

Widget _host(void Function(ScaffoldMessengerState messenger) onShow) => MaterialApp(
  home: Scaffold(
    body: Builder(
      builder: (context) => Center(
        child: TextButton(
          onPressed: () => onShow(ScaffoldMessenger.of(context)),
          child: const Text('show'),
        ),
      ),
    ),
  ),
);

void main() {
  test('noticeDuration 按字数限时，CJK 加倍权重，钳制 1–2 秒', () {
    expect(noticeDuration(''), const Duration(milliseconds: 1000));
    expect(noticeDuration('short'), const Duration(milliseconds: 1000));
    expect(noticeDuration('abcdefghijk'), const Duration(milliseconds: 1030));
    // 已归档「引擎会话」= 9 个 CJK 字符 ×2 单位：700 + 18×30 = 1240
    expect(noticeDuration('已归档「引擎会话」'), const Duration(milliseconds: 1240));
    expect(noticeDuration('失败' * 40), const Duration(milliseconds: 2000));
  });

  testWidgets('showNotice：收窄浮层、居中、按字数限时，点按即关', (tester) async {
    await tester.pumpWidget(_host((messenger) => messenger.showNotice('已归档「引擎会话」')));
    await tester.tap(find.text('show'));
    await tester.pumpAndSettle();

    final bar = tester.widget<SnackBar>(find.byType(SnackBar));
    expect(bar.width, noticeWidth);
    expect(bar.behavior, SnackBarBehavior.floating);
    expect(bar.duration, noticeDuration('已归档「引擎会话」'));
    expect(bar.action, isNull);
    expect(find.text('已归档「引擎会话」'), findsOneWidget);
    // SnackBar 外层无宽度的 Align 会撑到满宽，量可见 Material 才是实际横条宽度
    final material = find.descendant(of: find.byType(SnackBar), matching: find.byType(Material)).first;
    expect(tester.getSize(material).width, lessThanOrEqualTo(noticeWidth));
    expect(tester.getCenter(material).dx, closeTo(400, 1));

    await tester.tap(find.text('已归档「引擎会话」'));
    await tester.pumpAndSettle();
    expect(find.byType(SnackBar), findsNothing);
  });

  testWidgets('showUndoNotice：固定撤销窗口带「撤销」动作，需要时也能点掉', (tester) async {
    var undone = 0;
    await tester.pumpWidget(_host((messenger) => messenger.showUndoNotice('已删除「修 bug」', onUndo: () => undone++)));
    await tester.tap(find.text('show'));
    await tester.pumpAndSettle();

    final bar = tester.widget<SnackBar>(find.byType(SnackBar));
    expect(bar.duration, undoNoticeWindow);
    expect(bar.width, noticeWidth);
    expect(find.text('撤销'), findsOneWidget);

    await tester.tap(find.text('撤销'));
    await tester.pumpAndSettle();
    expect(undone, 1);
    expect(find.byType(SnackBar), findsNothing);
  });

  testWidgets('新提示顶掉当前与排队中的，不积压', (tester) async {
    await tester.pumpWidget(
      _host((messenger) {
        messenger.showNotice('第一条');
        messenger.showNotice('第二条');
        messenger.showNotice('第三条');
      }),
    );
    await tester.tap(find.text('show'));
    await tester.pumpAndSettle();
    expect(find.byType(SnackBar), findsOneWidget);
    expect(find.text('第三条'), findsOneWidget);
    expect(find.text('第一条'), findsNothing);
    expect(find.text('第二条'), findsNothing);
  });
}
