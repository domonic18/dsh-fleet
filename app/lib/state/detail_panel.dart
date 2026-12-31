import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'prefs.dart';

/// 详情面板的 tab（持久化按 name 存）
enum DetailTab { info, diff, files, usage, todo }

class DetailPanelState {
  const DetailPanelState({required this.open, required this.tab});

  final bool open;
  final DetailTab tab;
}

// 开合与所在 tab 都落在 prefs（默认展开、跨刷新记住）；这里只是把它们合成一份读模型
class DetailPanelController extends Notifier<DetailPanelState> {
  @override
  DetailPanelState build() {
    final prefs = ref.watch(prefsProvider.select((prefs) => (prefs.detailPanelOpen, prefs.detailPanelTab)));
    return DetailPanelState(
      open: prefs.$1,
      tab: DetailTab.values.firstWhere((tab) => tab.name == prefs.$2, orElse: () => DetailTab.info),
    );
  }

  void toggle() => setOpen(!state.open);

  void open() => setOpen(true);

  void close() => setOpen(false);

  void setOpen(bool value) => ref.read(prefsProvider.notifier).setDetailPanelOpen(value);

  void selectTab(DetailTab tab) => ref.read(prefsProvider.notifier).setDetailPanelTab(tab.name);
}

final detailPanelProvider = NotifierProvider<DetailPanelController, DetailPanelState>(DetailPanelController.new);
