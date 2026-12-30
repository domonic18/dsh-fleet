import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'prefs.dart';

const detailTabInfo = 'info';
const detailTabDiff = 'diff';
const detailTabFiles = 'files';
const detailTabUsage = 'usage';
const detailTabTodo = 'todo';

class DetailPanelState {
  const DetailPanelState({required this.open, required this.tab});

  final bool open;
  final String tab;
}

// 开合与所在 tab 都落在 prefs（默认展开、跨刷新记住）；这里只是把它们合成一份读模型
class DetailPanelController extends Notifier<DetailPanelState> {
  @override
  DetailPanelState build() {
    final prefs = ref.watch(prefsProvider.select((prefs) => (prefs.detailPanelOpen, prefs.detailPanelTab)));
    return DetailPanelState(open: prefs.$1, tab: prefs.$2.isEmpty ? detailTabInfo : prefs.$2);
  }

  void toggle() => setOpen(!state.open);

  void open() => setOpen(true);

  void close() => setOpen(false);

  void setOpen(bool value) => ref.read(prefsProvider.notifier).setDetailPanelOpen(value);

  void selectTab(String tab) => ref.read(prefsProvider.notifier).setDetailPanelTab(tab);
}

final detailPanelProvider = NotifierProvider<DetailPanelController, DetailPanelState>(DetailPanelController.new);
