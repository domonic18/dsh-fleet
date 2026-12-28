import 'package:flutter_riverpod/flutter_riverpod.dart';

const shellPageAgents = 0;
const shellPageAgentConfig = 1;
const shellPageModelConfig = 2;
const shellPageSettings = 3;

class ShellNavController extends Notifier<int> {
  @override
  int build() => shellPageAgents;

  void select(int page) => state = page;
}

final shellPageProvider = NotifierProvider<ShellNavController, int>(ShellNavController.new);

// 侧栏「新建对话」按钮跨页触发：对话页监听计数器自增后打开新建对话框
class NewChatRequestController extends Notifier<int> {
  @override
  int build() => 0;

  void request() => state = state + 1;
}

final newChatRequestProvider = NotifierProvider<NewChatRequestController, int>(NewChatRequestController.new);
