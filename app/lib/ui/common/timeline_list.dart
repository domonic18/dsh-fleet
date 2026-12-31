import 'package:material_ui/material_ui.dart';

import 'widgets.dart' show ReadingRow;

/// 时间线滚动列表：行内容经 ReadingRow 居中限宽，新内容到来时自动跟底
class TimelineList extends StatefulWidget {
  const TimelineList({required this.rows, required this.empty, required this.snap, super.key});

  final List<Widget> rows;
  final Widget empty;

  /// 变化即视为用户刚发了消息：无论之前翻到哪里都恢复跟随并贴底
  final int snap;

  @override
  State<TimelineList> createState() => _TimelineListState();
}

// 离底部不超过这个距离算「在底部」：新内容继续跟；更远则视为用户在往上翻，不再抢滚动
const _nearBottom = 80.0;

// 跟底的帧数上限：懒构建列表每跳一次范围估值都会变，正常两三帧收敛，异常时也有界退出
const _maxSettleTicks = 40;

class _TimelineListState extends State<TimelineList> {
  final _controller = ScrollController();
  double _extent = double.negativeInfinity;
  bool _follow = true;
  int _ticks = 0;

  @override
  void initState() {
    super.initState();
    _settleNextFrame();
  }

  @override
  void didUpdateWidget(TimelineList oldWidget) {
    super.didUpdateWidget(oldWidget);
    // 范围可能没变（比如只多了一条很矮的消息），所以把上次记的范围作废，强制再贴一次底
    if (widget.snap != oldWidget.snap) {
      _follow = true;
      _extent = double.negativeInfinity;
    }
    _settleNextFrame();
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _settleNextFrame() {
    WidgetsBinding.instance.addPostFrameCallback((_) => _settle());
  }

  // 懒构建列表的滚动范围先是估值，跳一次到不了真正的底部：每帧范围还在变就再跳，不变即到底
  void _settle() {
    if (!mounted || !_controller.hasClients) return;
    final max = _controller.position.maxScrollExtent;
    // 几何异常（无限高条目）时别跳：跳到 infinity 会让整条时间线空白且再也滚不回来
    if (!max.isFinite) return;
    if (!_follow || (max - _extent).abs() < 0.5) {
      _ticks = 0;
      return;
    }
    _extent = max;
    _controller.jumpTo(max);
    // 落点附近的行跳过去才真正构建出来，范围估值还会变：自己排一帧核对，不依赖别处触发重绘
    if (++_ticks < _maxSettleTicks) {
      WidgetsBinding.instance.scheduleFrame();
      _settleNextFrame();
    } else {
      _ticks = 0;
    }
  }

  bool _onScroll(ScrollNotification notification) {
    if (notification is ScrollUpdateNotification) {
      _follow = notification.metrics.maxScrollExtent - notification.metrics.pixels <= _nearBottom;
    }
    return false;
  }

  @override
  Widget build(BuildContext context) {
    final rows = widget.rows;
    if (rows.isEmpty) return widget.empty;
    return NotificationListener<ScrollUpdateNotification>(
      onNotification: _onScroll,
      child: ListView.builder(
        controller: _controller,
        padding: const EdgeInsets.symmetric(vertical: 8),
        itemCount: rows.length,
        itemBuilder: (context, index) => ReadingRow(rows[index]),
      ),
    );
  }
}
