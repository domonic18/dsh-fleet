import 'package:fleet/client/dto.dart';
import 'package:fleet/client/dto_devices.dart';
import 'package:fleet/ui/agents/list/bot_overview.dart';
import 'package:fleet/ui/devices/device_groups.dart';
import 'package:flutter_test/flutter_test.dart';

WorkspaceRecord _bot(String id, {String? deviceId, String? deviceName}) => WorkspaceRecord(
  id: id,
  path: '/srv/$id',
  name: id,
  addedAt: '2026-12-01T00:00:00.000Z',
  deviceId: deviceId,
  deviceName: deviceName,
);

BotSummary _summary(WorkspaceRecord workspace) => buildBotSummary(workspace, const []);

DeviceView _device(String id, DeviceStatus status) => DeviceView(
  id: id,
  name: '设备 $id',
  sshHost: id,
  remoteDir: '/srv',
  addedAt: '2026-12-01T00:00:00.000Z',
  status: status,
);

void main() {
  test('只有本机机器人：单组不显示分组头', () {
    final groups = groupBotsByDevice([_summary(_bot('a')), _summary(_bot('b'))], const []);
    expect(groups, hasLength(1));
    expect(groups.single.device, isNull);
    expect(groups.single.bots, hasLength(2));
    expect(groups.single.online, isTrue);
    expect(showDeviceGroupHeaders(groups), isFalse);
  });

  test('本机在前、远程按注册顺序；空设备组也保留（可从分组头添加机器人）', () {
    final groups = groupBotsByDevice(
      [_summary(_bot('a')), _summary(_bot('b', deviceId: 'dev1', deviceName: '设备 dev1'))],
      [_device('dev1', DeviceStatus.online), _device('dev2', DeviceStatus.offline)],
    );
    expect(groups.map((group) => group.device?.id), [null, 'dev1', 'dev2']);
    expect(groups[1].bots.single.workspace.id, 'b');
    expect(groups[2].bots, isEmpty);
    expect(groups[2].online, isFalse);
    expect(showDeviceGroupHeaders(groups), isTrue);
  });

  test('设备目录缺失 / 已移除的设备：按机器人自带设备名兜底分组，且不当作离线', () {
    final groups = groupBotsByDevice([_summary(_bot('a', deviceId: 'gone', deviceName: '旧机器'))], const []);
    expect(groups, hasLength(2));
    expect(groups.last.name, '旧机器');
    expect(groups.last.device, isNull);
    expect(groups.last.online, isTrue);
    expect(showDeviceGroupHeaders(groups), isTrue);
  });

  test('错误状态等同离线；connecting 不置灰', () {
    expect(groupBotsByDevice(const [], [_device('dev1', DeviceStatus.error)]).last.online, isFalse);
    expect(groupBotsByDevice(const [], [_device('dev1', DeviceStatus.connecting)]).last.online, isTrue);
  });
}
