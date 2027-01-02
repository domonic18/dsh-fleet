import 'dart:math' as math;

import 'sidebar_frame.dart';

// 窄于这个宽度挤压聊天区，右侧详情面板自动隐藏
const double detailPanelMinWidth = 1100;
// 文件预览列打开后，对话、预览、面板并排时各自的最小宽度
const double conversationMinWidth = 420;
const double previewMinWidth = 360;
const double detailPanelLeastWidth = 320;

/// 页面区（图标栏与分隔线之外）各列的排布。标题栏与 agents_page 都按它算——两边必须同判同宽，分隔线才对得上。
/// sidebarCollapsed：整条侧栏收起；conversationColumnCollapsed：工作台侧栏的会话列（第二列）收起。
/// panelFits：放得下面板；panelDocked：开着 + 放得下 + 有选中会话（hasSession）；conversationWidth 为 0 = 窗口太窄，预览列盖住对话列
typedef ShellColumns = ({
  bool panelFits,
  bool panelDocked,
  double panelWidth,
  double previewWidth,
  double conversationWidth,
});

ShellColumns shellColumnsLayout(
  double pageWidth, {
  required bool sidebarCollapsed,
  required bool conversationColumnCollapsed,
  required bool panelOpen,
  required bool previewOpen,
  bool hasSession = false,
}) {
  final panelWidth = (pageWidth * 0.3).clamp(detailPanelLeastWidth, 420.0).toDouble();
  final sidebarWidthTaken = sidebarCollapsed
      ? 0.0
      : shellDividerWidth + agentsSidebarWidth(conversationColumnCollapsed);
  if (!previewOpen) {
    final fits = pageWidth >= detailPanelMinWidth;
    final docked = panelOpen && fits && hasSession;
    // 面板停靠时对话列让出分隔线与面板宽；剩下的都归对话列
    final conversation = math.max(0.0, pageWidth - sidebarWidthTaken - (docked ? shellDividerWidth + panelWidth : 0.0));
    return (
      panelFits: fits,
      panelDocked: docked,
      panelWidth: panelWidth,
      previewWidth: 0,
      conversationWidth: conversation,
    );
  }
  final base = math.max(0.0, pageWidth - sidebarWidthTaken);
  final bothMin = conversationMinWidth + shellDividerWidth + previewMinWidth;
  final fitsWithPreview = base >= bothMin + shellDividerWidth + detailPanelLeastWidth;
  final panelDocked = panelOpen && hasSession && fitsWithPreview;
  // 三列并排时面板必要时收窄，先保对话与预览各自的最小宽
  final dockedWidth = panelDocked ? math.min(panelWidth, base - bothMin - shellDividerWidth) : 0.0;
  final rest = base - (panelDocked ? shellDividerWidth + dockedWidth : 0.0);
  if (rest < bothMin) {
    return (
      panelFits: fitsWithPreview,
      panelDocked: panelDocked,
      panelWidth: dockedWidth,
      previewWidth: base,
      conversationWidth: 0,
    );
  }
  final preview = ((rest - shellDividerWidth) / 2)
      .clamp(previewMinWidth, rest - shellDividerWidth - conversationMinWidth)
      .toDouble();
  return (
    panelFits: fitsWithPreview,
    panelDocked: panelDocked,
    panelWidth: dockedWidth,
    previewWidth: preview,
    conversationWidth: rest - shellDividerWidth - preview,
  );
}
