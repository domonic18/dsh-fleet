import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'package:fleet/client/dto.dart';
import 'package:fleet/client/dto_im.dart';
import 'package:fleet/state/im_state.dart';
import 'package:fleet/ui/agents/im_pair_dialog.dart';

import 'im_section_test.dart' show FakeImApi;

const _conversation = ConversationRecord(
  id: 'c1',
  workspaceId: 'w1',
  agentId: 'claude-code',
  kind: 'claude-code',
  title: '修 bug',
  createdAt: '',
  updatedAt: '',
  status: ConversationStatus.idle,
);

Widget wrap(Widget child, FakeImApi api) => ProviderScope(
  overrides: [imProvider.overrideWith(() => ImController(api: api))],
  child: MaterialApp(home: Scaffold(body: child)),
);

Future<void> settle(WidgetTester tester) async {
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 50));
}

const _online = ImChannel(id: 'feishu', label: '飞书', state: ImChannelState.online, botName: 'DSH Fleet');

void main() {
  testWidgets('通道已连接：自动给配对码与复制按钮', (tester) async {
    await tester.pumpWidget(
      wrap(const ImPairDialog(conversation: _conversation, channel: 'feishu'), FakeImApi(channelList: const [_online])),
    );
    await settle(tester);
    expect(find.text('pair 123456'), findsOneWidget);
    expect(find.textContaining('等待绑定'), findsOneWidget);
    expect(find.text('复制配对消息'), findsOneWidget);
  });

  testWidgets('通道未连接：给原因与「去设置连接」，不生成配对码', (tester) async {
    await tester.pumpWidget(wrap(const ImPairDialog(conversation: _conversation, channel: 'feishu'), FakeImApi()));
    await settle(tester);
    expect(find.textContaining('飞书通道还没连接'), findsOneWidget);
    expect(find.text('去设置连接'), findsOneWidget);
    expect(find.text('pair 123456'), findsNothing);
  });

  testWidgets('提权模式：说明不能绑，不提供配对码', (tester) async {
    const bypass = ConversationRecord(
      id: 'c1',
      workspaceId: 'w1',
      agentId: 'claude-code',
      kind: 'claude-code',
      title: '修 bug',
      createdAt: '',
      updatedAt: '',
      status: ConversationStatus.idle,
      permissionMode: 'bypassPermissions',
    );
    await tester.pumpWidget(
      wrap(const ImPairDialog(conversation: bypass, channel: 'feishu'), FakeImApi(channelList: const [_online])),
    );
    await settle(tester);
    expect(find.textContaining('IM 通道不允许绑定或发指令'), findsOneWidget);
    expect(find.text('pair 123456'), findsNothing);
  });

  testWidgets('已绑定：显示绑定信息并可解绑', (tester) async {
    final api = FakeImApi(
      channelList: const [_online],
      bindingList: const [
        ImBinding(
          channel: 'feishu',
          chatId: 'oc_1',
          conversationId: 'c1',
          boundAt: 'now',
          title: '修 bug',
          missing: false,
        ),
      ],
    );
    await tester.pumpWidget(wrap(const ImPairDialog(conversation: _conversation, channel: 'feishu'), api));
    await settle(tester);
    expect(find.textContaining('这个对话已绑定到飞书私聊'), findsOneWidget);
    expect(find.text('pair 123456'), findsNothing);
    await tester.tap(find.text('解绑'));
    await settle(tester);
    expect(api.unbindCalls, 1);
  });
}
