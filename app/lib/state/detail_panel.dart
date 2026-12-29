import 'package:flutter_riverpod/flutter_riverpod.dart';

const detailTabInfo = 'info';
const detailTabDiff = 'diff';
const detailTabFiles = 'files';
const detailTabUsage = 'usage';
const detailTabTodo = 'todo';

class DetailPanelState {
  const DetailPanelState({this.open = false, this.tab = detailTabInfo});

  final bool open;
  final String tab;

  DetailPanelState copyWith({bool? open, String? tab}) => DetailPanelState(open: open ?? this.open, tab: tab ?? this.tab);
}

class DetailPanelController extends Notifier<DetailPanelState> {
  @override
  DetailPanelState build() => const DetailPanelState();

  void toggle() => state = state.copyWith(open: !state.open);

  void close() => state = state.copyWith(open: false);

  void selectTab(String tab) => state = state.copyWith(tab: tab);
}

final detailPanelProvider = NotifierProvider<DetailPanelController, DetailPanelState>(DetailPanelController.new);
