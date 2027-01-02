import 'package:flutter_riverpod/flutter_riverpod.dart';

/// 外壳三页：工作台（对话）/ 设备（M5 SSH 远程设备）/ 设置
enum ShellPage { agents, devices, settings }

/// 设置页分区：Agent 实体管理 / 模型与 API / MCP 服务器 / 技能 / IM 通道 / 外观 / 关于
enum SettingsSection { agents, modelApi, mcp, skills, im, appearance, about }

class ShellNavController extends Notifier<ShellPage> {
  @override
  ShellPage build() => ShellPage.agents;

  void select(ShellPage page) => state = page;
}

final shellPageProvider = NotifierProvider<ShellNavController, ShellPage>(ShellNavController.new);

class SettingsSectionController extends Notifier<SettingsSection> {
  @override
  SettingsSection build() => SettingsSection.agents;

  void select(SettingsSection section) => state = section;
}

final settingsSectionProvider = NotifierProvider<SettingsSectionController, SettingsSection>(
  SettingsSectionController.new,
);

// 侧栏「新建对话」按钮跨页触发：对话页监听计数器自增后打开新建对话框；dshAgent 让 DSH 设置页「用它聊天」预选 DSH
typedef NewChatRequest = ({int seq, bool dshAgent});

class NewChatRequestController extends Notifier<NewChatRequest> {
  @override
  NewChatRequest build() => (seq: 0, dshAgent: false);

  void request({bool dshAgent = false}) => state = (seq: state.seq + 1, dshAgent: dshAgent);
}

final newChatRequestProvider = NotifierProvider<NewChatRequestController, NewChatRequest>(NewChatRequestController.new);
