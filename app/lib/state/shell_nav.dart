import 'package:flutter_riverpod/flutter_riverpod.dart';

const shellPageAgents = 0;
const shellPageSettings = 1;

// 设置页分区：Agent 实体管理 与 模型与 API 调用配置 分成两个设置项
const settingsSectionAgents = 0;
const settingsSectionModelApi = 1;
const settingsSectionAppearance = 2;
const settingsSectionAbout = 3;

class ShellNavController extends Notifier<int> {
  @override
  int build() => shellPageAgents;

  void select(int page) => state = page;
}

final shellPageProvider = NotifierProvider<ShellNavController, int>(ShellNavController.new);

class SettingsSectionController extends Notifier<int> {
  @override
  int build() => settingsSectionAgents;

  void select(int section) => state = section;
}

final settingsSectionProvider = NotifierProvider<SettingsSectionController, int>(SettingsSectionController.new);

// 侧栏「新建对话」按钮跨页触发：对话页监听计数器自增后打开新建对话框；nativeDsh 让 DSH 设置页「用它聊天」预选原生会话
typedef NewChatRequest = ({int seq, bool nativeDsh});

class NewChatRequestController extends Notifier<NewChatRequest> {
  @override
  NewChatRequest build() => (seq: 0, nativeDsh: false);

  void request({bool nativeDsh = false}) => state = (seq: state.seq + 1, nativeDsh: nativeDsh);
}

final newChatRequestProvider = NotifierProvider<NewChatRequestController, NewChatRequest>(NewChatRequestController.new);
