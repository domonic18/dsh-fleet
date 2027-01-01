import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'package:fleet/client/dto_im.dart';
import 'package:fleet/state/im_state.dart';
import 'package:fleet/ui/settings/im_connect_dialog.dart';
import 'package:fleet/ui/settings/im_section.dart';

class FakeImApi extends ImApi {
  FakeImApi({this.channelList = const [], this.bindingList = const []});

  final List<ImChannel> channelList;
  final List<ImBinding> bindingList;
  int unbindCalls = 0;

  @override
  Future<List<ImChannel>> channels() async => channelList;

  @override
  Future<List<ImBinding>> bindings() async => bindingList;

  @override
  Future<ImPairTicket> beginPair(String conversationId, String channel) async =>
      ImPairTicket(code: '123456', expiresAt: DateTime.now().millisecondsSinceEpoch + 3600000);

  @override
  Future<void> unbind(String conversationId, String channel) async {
    unbindCalls += 1;
  }
}

const _unconfigured = ImChannel(id: 'feishu', label: '飞书', state: ImChannelState.unconfigured);
const _online = ImChannel(
  id: 'feishu',
  label: '飞书',
  state: ImChannelState.online,
  botName: 'DSH Fleet',
  ownerName: '张三',
);

Widget wrap(Widget child, FakeImApi api) => ProviderScope(
  overrides: [imProvider.overrideWith(() => ImController(api: api))],
  child: MaterialApp(home: Scaffold(body: child)),
);

Future<void> settle(WidgetTester tester) async {
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 50));
}

void main() {
  test('IM DTO：通道 / 绑定 / 配对码 / 注册结果', () {
    final channel = ImChannel.fromJson({
      'id': 'feishu',
      'label': '飞书',
      'state': 'error',
      'detail': '事件连接断开',
      'ownerId': 'ou_1',
    });
    expect(channel.state, ImChannelState.error);
    expect(channel.detail, '事件连接断开');
    expect(channel.configured, isTrue);
    expect(channel.online, isFalse);
    expect(
      ImChannel.fromJson({'id': 'feishu', 'label': '飞书', 'state': 'online', 'botName': 'DSH Fleet'}).online,
      isTrue,
    );
    expect(ImChannel.fromJson({'id': 'feishu', 'label': '飞书', 'state': 'unconfigured'}).configured, isFalse);

    final binding = ImBinding.fromJson({
      'channel': 'feishu',
      'chatId': 'oc_1',
      'conversationId': 'c1',
      'boundAt': 'now',
      'title': '修 bug',
      'missing': false,
    });
    expect(binding.title, '修 bug');
    expect(binding.missing, isFalse);

    final ticket = ImPairTicket.fromJson({'code': '123456', 'expiresAt': 1000});
    expect(ticket.code, '123456');
    expect(ticket.expiresAt, 1000);

    expect(ImRegisterOutcome.fromJson({'status': 'pending', 'intervalSec': 5}).status, ImRegisterStatus.pending);
    expect(ImRegisterOutcome.fromJson({'status': 'expired'}).status, ImRegisterStatus.expired);
    final done = ImRegisterOutcome.fromJson({
      'status': 'completed',
      'appId': 'cli_1',
      'ownerName': '张三',
      'botName': 'DSH Fleet',
    });
    expect(done.status, ImRegisterStatus.completed);
    expect(done.ownerName, '张三');
    expect(ImRegisterOutcome.fromJson({'status': 'denied', 'message': '用户拒绝'}).message, '用户拒绝');
  });

  testWidgets('设置 › IM 通道：未连接给「连接」', (tester) async {
    await tester.pumpWidget(wrap(const ImSection(), FakeImApi(channelList: const [_unconfigured])));
    await settle(tester);
    expect(find.text('飞书'), findsOneWidget);
    expect(find.text('连接'), findsOneWidget);
    expect(find.text('扫码新建或选已有飞书机器人，密钥留在本机'), findsOneWidget);
  });

  testWidgets('设置 › IM 通道：已连接显示身份与「详情」', (tester) async {
    await tester.pumpWidget(wrap(const ImSection(), FakeImApi(channelList: const [_online])));
    await settle(tester);
    expect(find.text('已连接 · DSH Fleet · 张三'), findsOneWidget);
    expect(find.text('详情'), findsOneWidget);
  });

  testWidgets('设置 › IM 通道：错误显示原因', (tester) async {
    await tester.pumpWidget(
      wrap(
        const ImSection(),
        FakeImApi(
          channelList: const [ImChannel(id: 'feishu', label: '飞书', state: ImChannelState.error, detail: '事件连接断开')],
        ),
      ),
    );
    await settle(tester);
    expect(find.text('事件连接断开'), findsOneWidget);
  });

  testWidgets('点「连接」打开扫码对话框：二维码与倒计时，轮询成功后变已连接', (tester) async {
    final begin = ImRegisterBegin(
      verificationUrl: 'https://open.feishu.cn/page/launcher?user_code=ABCD',
      expiresAt: DateTime.now().millisecondsSinceEpoch + 600000,
      intervalSec: 1,
    );
    var polls = 0;
    await tester.pumpWidget(
      wrap(
        FeishuConnectDialog(
          beginRegister: () async => begin,
          pollRegister: () async {
            polls += 1;
            return polls < 2
                ? const ImRegisterOutcome(status: ImRegisterStatus.pending, intervalSec: 1)
                : const ImRegisterOutcome(
                    status: ImRegisterStatus.completed,
                    appId: 'cli_1',
                    botName: 'DSH Fleet',
                    ownerName: '张三',
                  );
          },
        ),
        FakeImApi(channelList: const [_unconfigured]),
      ),
    );
    await settle(tester);
    expect(find.text('连接飞书'), findsOneWidget);
    expect(find.textContaining('等待扫码'), findsOneWidget);
    expect(find.textContaining('可新建机器人，也可选择已有应用'), findsOneWidget);
    expect(find.text('在浏览器中打开'), findsOneWidget);
    expect(find.text('复制链接'), findsOneWidget);

    await tester.pump(const Duration(seconds: 2));
    await settle(tester);
    expect(find.text('已连接 DSH Fleet'), findsOneWidget);
    expect(find.textContaining('绑定一个对话'), findsOneWidget);
  });

  testWidgets('扫码注册失败：给出原因并可重新开始', (tester) async {
    await tester.pumpWidget(
      wrap(
        FeishuConnectDialog(
          beginRegister: () async =>
              const ImRegisterBegin(verificationUrl: 'https://x.test/launcher', expiresAt: 0, intervalSec: 1),
          pollRegister: () async => const ImRegisterOutcome(status: ImRegisterStatus.denied, message: '用户拒绝了创建'),
        ),
        FakeImApi(),
      ),
    );
    await tester.pump(const Duration(seconds: 2));
    await settle(tester);
    expect(find.text('用户拒绝了创建'), findsOneWidget);
    expect(find.text('重新开始'), findsOneWidget);
  });
}
