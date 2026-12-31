import 'api.dart';
import 'dto_im.dart';

// 路由字符串只出现在接口层：/api/im/*
Future<List<ImChannel>> fetchImChannels() async {
  final map = await getJson('/api/im/channels');
  return [for (final item in map['channels'] as List) ImChannel.fromJson(item as Map<String, dynamic>)];
}

Future<List<ImBinding>> fetchImBindings() async {
  final map = await getJson('/api/im/bindings');
  return [for (final item in map['bindings'] as List) ImBinding.fromJson(item as Map<String, dynamic>)];
}

Future<ImPairTicket> beginImPair(String conversationId, {String channel = 'feishu'}) async {
  final map = await postJson('/api/im/bindings/create', {'conversationId': conversationId, 'channel': channel});
  return ImPairTicket.fromJson(map);
}

Future<void> removeImBinding(String conversationId, {String channel = 'feishu'}) =>
    postJson('/api/im/bindings/remove', {'conversationId': conversationId, 'channel': channel});

Future<ImRegisterBegin> beginFeishuRegister() async {
  final map = await postJson('/api/im/feishu/register/begin', {});
  return ImRegisterBegin.fromJson(map);
}

Future<ImRegisterOutcome> pollFeishuRegister() async {
  final map = await postJson('/api/im/feishu/register/poll', {});
  return ImRegisterOutcome.fromJson(map['outcome'] as Map<String, dynamic>);
}

Future<void> disconnectFeishu() => postJson('/api/im/feishu/disconnect', {});
