import 'package:fleet/ui/agents/list/bot_avatar.dart';
import 'package:fleet/ui/agents/list/bot_avatar_picker.dart';
import 'package:fleet/ui/common/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  test('botAvatarGlyph / botAvatarFill：缺省与未知值回落默认', () {
    expect(botAvatarGlyph(null), defaultBotAvatarGlyph);
    expect(botAvatarGlyph('no_such_icon'), defaultBotAvatarGlyph);
    expect(botAvatarGlyph('code'), Icons.code);
    expect(botAvatarGlyph('rocket'), Icons.rocket_launch_outlined);

    expect(botAvatarFill(null), isNull);
    expect(botAvatarFill('blue'), isNull);
    expect(botAvatarFill('#3B82F6'), const Color(0xFF3B82F6));
    expect(botAvatarFill('#22c55e'), const Color(0xFF22C55E));
  });

  testWidgets('BotAvatar：默认主题色 + smart_toy，自定义图标颜色 + 状态点', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: Row(
            children: [
              BotAvatar(key: ValueKey('default')),
              BotAvatar(
                key: ValueKey('custom'),
                iconId: 'code',
                colorHex: '#22c55e',
                size: 48,
                tone: StatusTone.running,
              ),
            ],
          ),
        ),
      ),
    );
    final defaultAvatar = tester.widget<BotAvatar>(find.byKey(const ValueKey('default')));
    expect(defaultAvatar.iconId, isNull);
    expect(find.byIcon(defaultBotAvatarGlyph), findsOneWidget);

    final customDecorations = tester
        .widgetList<Container>(
          find.descendant(of: find.byKey(const ValueKey('custom')), matching: find.byType(Container)),
        )
        .map((c) => c.decoration)
        .whereType<BoxDecoration>()
        .toList();
    expect(customDecorations.any((d) => d.color == const Color(0xFF22C55E) && d.shape == BoxShape.circle), isTrue);
    final icon = tester.widget<Icon>(
      find.descendant(of: find.byKey(const ValueKey('custom')), matching: find.byIcon(Icons.code)),
    );
    expect(icon.size, 24);
    expect(icon.color, const Color(0xFFFFFFFF));
    expect(find.byType(StatusDot), findsOneWidget);
  });

  testWidgets('头像选择对话框：选图标与颜色后保存返回所选值', (tester) async {
    BotAvatarSelection? result;
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () async {
              result = await showBotAvatarPickerDialog(context);
            },
            child: const Text('open'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    expect(find.text('机器人头像'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('bot-avatar-icon-code')));
    await tester.tap(find.byKey(const ValueKey('bot-avatar-color-#3b82f6')));
    await tester.pump();
    await tester.tap(find.text('保存'));
    await tester.pumpAndSettle();
    expect(result?.iconId, 'code');
    expect(result?.colorHex, '#3b82f6');
  });

  testWidgets('头像选择对话框：选回默认项返回 null，取消返回 null', (tester) async {
    BotAvatarSelection? result;
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () async {
              result = await showBotAvatarPickerDialog(context, iconId: 'rocket', colorHex: '#f97316');
            },
            child: const Text('open'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const ValueKey('bot-avatar-icon-smart_toy')));
    await tester.tap(find.byKey(const ValueKey('bot-avatar-color-default')));
    await tester.pump();
    await tester.tap(find.text('保存'));
    await tester.pumpAndSettle();
    expect(result, isNotNull);
    expect(result?.iconId, isNull);
    expect(result?.colorHex, isNull);

    result = const BotAvatarSelection(iconId: 'keep');
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('取消'));
    await tester.pumpAndSettle();
    expect(result, isNull);
  });
}
