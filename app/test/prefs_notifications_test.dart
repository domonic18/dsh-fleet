import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:fleet/client/dto.dart';
import 'package:fleet/client/notifications.dart' show notificationPermission, notificationUnsupported;
import 'package:fleet/client/prefs.dart';
import 'package:fleet/main.dart';
import 'package:fleet/state/app_notifications.dart';
import 'package:fleet/state/prefs.dart';
import 'package:fleet/ui/common/settings_kit.dart';
import 'package:fleet/ui/settings/appearance_section.dart';

ConversationRecord _conv(String id, ConversationStatus status, {String title = 'T'}) => ConversationRecord(
  id: id,
  workspaceId: 'w',
  agentId: 'claude-code',
  kind: 'claude-code',
  title: title,
  createdAt: '',
  updatedAt: '',
  status: status,
);

AgentsState _state(List<ConversationRecord> conversations, Map<String, int> pending) => AgentsState(
  workspaces: const [],
  conversations: conversations,
  pendingRequests: pending,
  catalog: const [],
  home: '/h',
  dataDir: '/d',
);

class _FakePermission extends NotificationPermissionController {
  _FakePermission(this.initial, {this.result = 'granted'});

  final String initial;
  final String result;
  var requests = 0;

  @override
  String build() => initial;

  @override
  Future<bool> request() async {
    requests++;
    state = result;
    return result == 'granted';
  }
}

Widget _appearance({NotificationPermissionController? permission}) => ProviderScope(
  overrides: [if (permission != null) notificationPermissionProvider.overrideWith(() => permission)],
  child: const MaterialApp(home: Scaffold(body: AppearanceSection())),
);

Finder _rowSwitch(String label) => find.descendant(
  of: find.ancestor(of: find.text(label), matching: find.byType(SettingsRow)),
  matching: find.byType(Switch),
);

void main() {
  setUp(() {
    writePref('fleet.fontSize', '');
    writePref('fleet.enterSends', '');
    writePref('fleet.notifyEnabled', '');
  });

  group('notifyTransitions', () {
    test('running 回合结束：完成与出错文案', () {
      final before = _state([_conv('c', ConversationStatus.running, title: '修 bug')], {});
      final done = notifyTransitions(before, _state([_conv('c', ConversationStatus.idle, title: '修 bug')], {}));
      expect(done.single.title, '修 bug');
      expect(done.single.body, '回合完成');
      final failed = notifyTransitions(before, _state([_conv('c', ConversationStatus.error, title: '修 bug')], {}));
      expect(failed.single.body, '回合出错');
    });

    test('空标题回落「新对话」', () {
      final notices = notifyTransitions(
        _state([_conv('c', ConversationStatus.running, title: '')], {}),
        _state([_conv('c', ConversationStatus.idle, title: '')], {}),
      );
      expect(notices.single.title, '新对话');
    });

    test('待审批数增加：单条与多条文案', () {
      final before = _state([_conv('c', ConversationStatus.running)], {'c': 0});
      final one = notifyTransitions(before, _state([_conv('c', ConversationStatus.running)], {'c': 1}));
      expect(one.single.body, '等待审批或回复');
      final many = notifyTransitions(before, _state([_conv('c', ConversationStatus.running)], {'c': 3}));
      expect(many.single.body, '有 3 条待审批');
    });

    test('回合结束与待审批增加同时发生只发一条（回合结束优先）', () {
      final before = _state([_conv('c', ConversationStatus.running)], {'c': 0});
      final notices = notifyTransitions(before, _state([_conv('c', ConversationStatus.idle)], {'c': 1}));
      expect(notices, hasLength(1));
      expect(notices.single.body, '回合完成');
    });

    test('新建对话、状态未变、待审批未增加不发通知', () {
      expect(notifyTransitions(_state([], {}), _state([_conv('c', ConversationStatus.running)], {})), isEmpty);
      expect(
        notifyTransitions(
          _state([_conv('c', ConversationStatus.idle)], {}),
          _state([_conv('c', ConversationStatus.idle)], {}),
        ),
        isEmpty,
      );
      expect(
        notifyTransitions(
          _state([_conv('c', ConversationStatus.running)], {'c': 2}),
          _state([_conv('c', ConversationStatus.running)], {'c': 2}),
        ),
        isEmpty,
      );
      expect(
        notifyTransitions(
          _state([_conv('c', ConversationStatus.running)], {'c': 2}),
          _state([_conv('c', ConversationStatus.running)], {'c': 1}),
        ),
        isEmpty,
      );
    });
  });

  group('NotificationsGateway', () {
    test('开关开 ∧ 页面隐藏 ∧ 已授权 才弹通知', () {
      final shown = <String>[];
      var enabled = true, hidden = true, permission = 'granted';
      final gateway = NotificationsGateway(
        enabled: () => enabled,
        hidden: () => hidden,
        permission: () => permission,
        show: (title, body) => shown.add('$title|$body'),
      );
      const notice = TransitionNotice(title: 'T', body: 'B');
      gateway.deliver(notice);
      hidden = false;
      gateway.deliver(notice);
      hidden = true;
      permission = 'default';
      gateway.deliver(notice);
      permission = 'granted';
      enabled = false;
      gateway.deliver(notice);
      expect(shown, ['T|B']);
    });
  });

  group('PrefsController', () {
    test('默认值：M / Enter 发送 / 通知关', () {
      final container = ProviderContainer();
      addTearDown(container.dispose);
      final prefs = container.read(prefsProvider);
      expect(prefs.fontSize, FontSizeOption.medium);
      expect(prefs.enterSends, isTrue);
      expect(prefs.notifyEnabled, isFalse);
    });

    test('改动写入存储，新容器读回', () {
      final container = ProviderContainer();
      addTearDown(container.dispose);
      final notifier = container.read(prefsProvider.notifier);
      notifier.setFontSize(FontSizeOption.xlarge);
      notifier.setEnterSends(false);
      notifier.setNotifyEnabled(true);
      final next = ProviderContainer();
      addTearDown(next.dispose);
      final restored = next.read(prefsProvider);
      expect(restored.fontSize, FontSizeOption.xlarge);
      expect(restored.enterSends, isFalse);
      expect(restored.notifyEnabled, isTrue);
    });
  });

  group('AppearanceSection', () {
    testWidgets('VM 环境（unsupported）：显示三项，通知开关降级提示', (tester) async {
      await tester.pumpWidget(_appearance());
      expect(find.text('字号'), findsOneWidget);
      expect(find.text('Enter 发送'), findsOneWidget);
      expect(find.text('桌面通知'), findsOneWidget);
      expect(find.text('当前环境不支持桌面通知'), findsOneWidget);
      await tester.tap(_rowSwitch('桌面通知'));
      await tester.pump();
      expect(find.text('当前环境不支持桌面通知'), findsWidgets);
      final container = ProviderScope.containerOf(tester.element(find.byType(AppearanceSection)));
      expect(container.read(prefsProvider).notifyEnabled, isFalse);
    });

    testWidgets('字号档位切换写入 prefs', (tester) async {
      await tester.pumpWidget(_appearance());
      await tester.tap(find.text('L'));
      await tester.pump();
      final container = ProviderScope.containerOf(tester.element(find.byType(AppearanceSection)));
      expect(container.read(prefsProvider).fontSize, FontSizeOption.large);
      expect(readPref('fleet.fontSize'), 'large');
    });

    testWidgets('关闭 Enter 发送写入 prefs', (tester) async {
      await tester.pumpWidget(_appearance());
      await tester.tap(_rowSwitch('Enter 发送'));
      await tester.pump();
      final container = ProviderScope.containerOf(tester.element(find.byType(AppearanceSection)));
      expect(container.read(prefsProvider).enterSends, isFalse);
      expect(readPref('fleet.enterSends'), '0');
    });

    testWidgets('已授权：开启通知写入 prefs', (tester) async {
      await tester.pumpWidget(_appearance(permission: _FakePermission('granted')));
      expect(find.text('回合完成或等待审批时，页面在后台弹出系统通知'), findsOneWidget);
      await tester.tap(_rowSwitch('桌面通知'));
      await tester.pump();
      final container = ProviderScope.containerOf(tester.element(find.byType(AppearanceSection)));
      expect(container.read(prefsProvider).notifyEnabled, isTrue);
    });

    testWidgets('未决：开启时请求权限，获准后写入 prefs', (tester) async {
      final permission = _FakePermission('default');
      await tester.pumpWidget(_appearance(permission: permission));
      expect(find.text('开启时浏览器会请求通知权限'), findsOneWidget);
      await tester.tap(_rowSwitch('桌面通知'));
      await tester.pumpAndSettle();
      expect(permission.requests, 1);
      final container = ProviderScope.containerOf(tester.element(find.byType(AppearanceSection)));
      expect(container.read(prefsProvider).notifyEnabled, isTrue);
    });

    testWidgets('已拒绝：提示去站点设置并在权限未授予前保持关闭（default 拒绝分支）', (tester) async {
      final permission = _FakePermission('default', result: 'denied');
      await tester.pumpWidget(_appearance(permission: permission));
      await tester.tap(_rowSwitch('桌面通知'));
      await tester.pumpAndSettle();
      expect(find.text('未获得通知权限'), findsOneWidget);
      final container = ProviderScope.containerOf(tester.element(find.byType(AppearanceSection)));
      expect(container.read(prefsProvider).notifyEnabled, isFalse);
    });
  });

  testWidgets('FleetApp 按字号档位设置全局 textScaler，改档即时生效', (tester) async {
    writePref('fleet.fontSize', 'large');
    await tester.pumpWidget(
      const ProviderScope(
        child: FleetApp(home: Scaffold(body: Text('示例'))),
      ),
    );
    var scaler = MediaQuery.textScalerOf(tester.element(find.text('示例')));
    expect(scaler.scale(10), closeTo(11.5, 1e-9));
    final container = ProviderScope.containerOf(tester.element(find.text('示例')));
    container.read(prefsProvider.notifier).setFontSize(FontSizeOption.small);
    await tester.pump();
    scaler = MediaQuery.textScalerOf(tester.element(find.text('示例')));
    expect(scaler.scale(10), closeTo(9, 1e-9));
  });

  test('VM 通知桩：权限 unsupported', () {
    expect(notificationPermission(), notificationUnsupported);
  });
}
