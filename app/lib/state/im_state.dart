import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../client/dto_im.dart';
import '../client/im_api.dart';

class ImState {
  const ImState({required this.channels, required this.bindings, required this.loaded, this.error});

  final List<ImChannel> channels;
  final List<ImBinding> bindings;
  final bool loaded;
  final String? error;

  ImChannel? byId(String id) {
    for (final channel in channels) {
      if (channel.id == id) return channel;
    }
    return null;
  }

  /// 对话在该通道上的绑定（v1 只有 feishu）
  ImBinding? bindingFor(String conversationId, {String channel = 'feishu'}) {
    for (final binding in bindings) {
      if (binding.channel == channel && binding.conversationId == conversationId) return binding;
    }
    return null;
  }
}

/// 通道与绑定的数据面：单测用子类替换，页面不必知道 HTTP
class ImApi {
  const ImApi();

  Future<List<ImChannel>> channels() => fetchImChannels();
  Future<List<ImBinding>> bindings() => fetchImBindings();
  Future<ImPairTicket> beginPair(String conversationId, String channel) =>
      beginImPair(conversationId, channel: channel);
  Future<void> unbind(String conversationId, String channel) => removeImBinding(conversationId, channel: channel);
  Future<void> disconnect() => disconnectFeishu();
}

/// M6 IM 通道与绑定：5s 轮询镜像服务端；配对 / 解绑 / 断开后立即刷新
class ImController extends Notifier<ImState> {
  ImController({this.api = const ImApi()});

  final ImApi api;
  Timer? _timer;
  int _requested = 0;
  int _applied = 0;

  @override
  ImState build() {
    _timer?.cancel();
    _timer = Timer.periodic(const Duration(seconds: 5), (_) => refresh());
    ref.onDispose(() => _timer?.cancel());
    Future.microtask(refresh);
    return const ImState(channels: [], bindings: [], loaded: false);
  }

  Future<void> refresh() async {
    final requested = ++_requested;
    try {
      final channels = await api.channels();
      final bindings = await api.bindings();
      // 慢到的旧轮询不能把状态改回去
      if (requested < _applied) return;
      _applied = requested;
      if (state.loaded &&
          state.error == null &&
          _sameChannels(state.channels, channels) &&
          _sameBindings(state.bindings, bindings)) {
        return;
      }
      state = ImState(channels: channels, bindings: bindings, loaded: true);
    } catch (error) {
      if (requested < _applied) return;
      _applied = requested;
      if (state.error == '$error') return;
      state = ImState(channels: state.channels, bindings: state.bindings, loaded: state.loaded, error: '$error');
    }
  }

  Future<ImPairTicket> beginPair(String conversationId, {String channel = 'feishu'}) async {
    final ticket = await api.beginPair(conversationId, channel);
    await refresh();
    return ticket;
  }

  Future<void> unbind(String conversationId, {String channel = 'feishu'}) async {
    await api.unbind(conversationId, channel);
    await refresh();
  }

  Future<void> disconnect() async {
    await api.disconnect();
    await refresh();
  }
}

bool _sameChannels(List<ImChannel> a, List<ImChannel> b) {
  if (a.length != b.length) return false;
  for (var i = 0; i < a.length; i++) {
    final (x, y) = (a[i], b[i]);
    if (x.id != y.id ||
        x.label != y.label ||
        x.state != y.state ||
        x.detail != y.detail ||
        x.ownerId != y.ownerId ||
        x.ownerName != y.ownerName ||
        x.botName != y.botName) {
      return false;
    }
  }
  return true;
}

bool _sameBindings(List<ImBinding> a, List<ImBinding> b) {
  if (a.length != b.length) return false;
  for (var i = 0; i < a.length; i++) {
    final (x, y) = (a[i], b[i]);
    if (x.channel != y.channel ||
        x.chatId != y.chatId ||
        x.conversationId != y.conversationId ||
        x.title != y.title ||
        x.missing != y.missing) {
      return false;
    }
  }
  return true;
}

final imProvider = NotifierProvider<ImController, ImState>(ImController.new);
