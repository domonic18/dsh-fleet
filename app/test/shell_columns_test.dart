import 'package:fleet/ui/shell/columns.dart';
import 'package:fleet/ui/shell/sidebar_frame.dart' show botColumnWidth, shellDividerWidth, sidebarWidth;
import 'package:flutter_test/flutter_test.dart';

// 侧栏展开且会话列展开占掉的宽（分隔线 + 机器人列 + 分隔线 + 会话列）
const _sidebar = shellDividerWidth + botColumnWidth + shellDividerWidth + sidebarWidth;
// 会话列收起（默认）时侧栏占掉的宽（分隔线 + 机器人列）
const _collapsedSidebar = shellDividerWidth + botColumnWidth;

void main() {
  group('shellColumnsLayout：无预览', () {
    test('面板关：不放面板，对话列吃掉页面区', () {
      final columns = shellColumnsLayout(
        1200,
        sidebarCollapsed: false,
        conversationColumnCollapsed: false,
        panelOpen: false,
        previewOpen: false,
        hasSession: true,
      );
      expect(columns.panelDocked, isFalse);
      expect(columns.panelFits, isTrue);
      expect(columns.previewWidth, 0);
      expect(columns.conversationWidth, 1200 - _sidebar);
      // 面板宽按页面区 30% 取，钳在 320–420
      expect(columns.panelWidth, closeTo(360, 1e-9));
    });

    test('面板开且有会话：放得下才停靠；1100 是门槛', () {
      final fits = shellColumnsLayout(
        detailPanelMinWidth,
        sidebarCollapsed: true,
        conversationColumnCollapsed: false,
        panelOpen: true,
        previewOpen: false,
        hasSession: true,
      );
      expect(fits.panelFits, isTrue);
      expect(fits.panelDocked, isTrue);
      // 对话列让出分隔线与面板宽
      expect(fits.conversationWidth, detailPanelMinWidth - shellDividerWidth - fits.panelWidth);
      expect(fits.conversationWidth + shellDividerWidth + fits.panelWidth, detailPanelMinWidth);
      final narrow = shellColumnsLayout(
        detailPanelMinWidth - 1,
        sidebarCollapsed: true,
        conversationColumnCollapsed: false,
        panelOpen: true,
        previewOpen: false,
        hasSession: true,
      );
      expect(narrow.panelFits, isFalse);
      expect(narrow.panelDocked, isFalse);
      // 没有选中会话时放得下也不停靠（不占位）
      final noSession = shellColumnsLayout(
        1400,
        sidebarCollapsed: false,
        conversationColumnCollapsed: false,
        panelOpen: true,
        previewOpen: false,
      );
      expect(noSession.panelFits, isTrue);
      expect(noSession.panelDocked, isFalse);
      expect(noSession.conversationWidth, 1400 - _sidebar);
    });

    test('面板宽钳制到 320–420', () {
      expect(
        shellColumnsLayout(
          400,
          sidebarCollapsed: false,
          conversationColumnCollapsed: false,
          panelOpen: true,
          previewOpen: false,
          hasSession: true,
        ).panelWidth,
        320,
      );
      expect(
        shellColumnsLayout(
          1400,
          sidebarCollapsed: false,
          conversationColumnCollapsed: false,
          panelOpen: true,
          previewOpen: false,
          hasSession: true,
        ).panelWidth,
        closeTo(1400 * 0.3, 1e-9),
      );
      expect(
        shellColumnsLayout(
          1600,
          sidebarCollapsed: false,
          conversationColumnCollapsed: false,
          panelOpen: true,
          previewOpen: false,
          hasSession: true,
        ).panelWidth,
        420,
      );
    });
  });

  group('shellColumnsLayout：打开文件预览', () {
    test('宽窗口三列并排：对话与预览平分余量，面板收到不超自身宽', () {
      // 页面区 1639 − 侧栏 466 = 1173：对话保底 420 ｜ 预览保底 360 ｜ 面板先让到 391
      final columns = shellColumnsLayout(
        1639,
        sidebarCollapsed: false,
        conversationColumnCollapsed: false,
        panelOpen: true,
        previewOpen: true,
        hasSession: true,
      );
      expect(columns.panelFits, isTrue);
      expect(columns.panelDocked, isTrue);
      expect(columns.panelWidth, closeTo(391, 1e-9));
      expect(columns.previewWidth, previewMinWidth);
      expect(columns.conversationWidth, conversationMinWidth);
      // 三列 + 两道分隔线正好铺满
      expect(
        columns.conversationWidth + shellDividerWidth + columns.previewWidth + shellDividerWidth + columns.panelWidth,
        closeTo(1639 - _sidebar, 1e-9),
      );
    });

    test('三列刚好放得下：面板让到下限 320，对话与预览各保底 420 / 360', () {
      final base =
          conversationMinWidth + shellDividerWidth + previewMinWidth + shellDividerWidth + detailPanelLeastWidth;
      final columns = shellColumnsLayout(
        base + _sidebar,
        sidebarCollapsed: false,
        conversationColumnCollapsed: false,
        panelOpen: true,
        previewOpen: true,
        hasSession: true,
      );
      expect(columns.panelDocked, isTrue);
      expect(columns.panelWidth, detailPanelLeastWidth);
      // 剩余 781：预览对半分 390 但对话保底 420 → 预览 360
      expect(columns.conversationWidth, conversationMinWidth);
      expect(columns.previewWidth, previewMinWidth);
      expect(
        columns.conversationWidth + shellDividerWidth + columns.previewWidth + shellDividerWidth + columns.panelWidth,
        closeTo(base, 1e-9),
      );
    });

    test('三列放不下：面板隐藏，对话与预览两列平分', () {
      final columns = shellColumnsLayout(
        1366,
        sidebarCollapsed: false,
        conversationColumnCollapsed: false,
        panelOpen: true,
        previewOpen: true,
        hasSession: true,
      );
      final base = 1366 - _sidebar;
      expect(columns.panelFits, isFalse);
      expect(columns.panelDocked, isFalse);
      expect(columns.panelWidth, 0);
      expect(columns.conversationWidth + shellDividerWidth + columns.previewWidth, closeTo(base, 1e-9));
      expect(columns.previewWidth, closeTo((base - shellDividerWidth) / 2, 1e-9));
    });

    test('收起侧栏后三列又能并排，面板回到页面区 30%', () {
      final columns = shellColumnsLayout(
        1366,
        sidebarCollapsed: true,
        conversationColumnCollapsed: false,
        panelOpen: true,
        previewOpen: true,
        hasSession: true,
      );
      expect(columns.panelDocked, isTrue);
      expect(columns.panelWidth, closeTo(1366 * 0.3, 1e-9));
    });

    test('连对话 + 预览两份最小宽都不够：预览盖住对话列（conversationWidth 0，预览占满页面区）', () {
      final page = _sidebar + conversationMinWidth + shellDividerWidth + previewMinWidth - 1;
      final columns = shellColumnsLayout(
        page,
        sidebarCollapsed: false,
        conversationColumnCollapsed: false,
        panelOpen: false,
        previewOpen: true,
        hasSession: true,
      );
      expect(columns.conversationWidth, 0);
      expect(columns.previewWidth, page - _sidebar);
      expect(columns.panelDocked, isFalse);
    });

    test('预览只有半屏宽：对话保底 420，预览吃剩下的', () {
      final base = conversationMinWidth + shellDividerWidth + previewMinWidth + 40;
      final columns = shellColumnsLayout(
        base + _sidebar,
        sidebarCollapsed: false,
        conversationColumnCollapsed: false,
        panelOpen: false,
        previewOpen: true,
        hasSession: true,
      );
      expect(columns.conversationWidth, conversationMinWidth);
      expect(columns.previewWidth, previewMinWidth + 40);
    });

    test('面板开着但没有选中会话：面板不占位，只分对话与预览', () {
      final columns = shellColumnsLayout(
        1200,
        sidebarCollapsed: true,
        conversationColumnCollapsed: false,
        panelOpen: true,
        previewOpen: true,
      );
      expect(columns.panelDocked, isFalse);
      expect(columns.conversationWidth + shellDividerWidth + columns.previewWidth, closeTo(1200, 1e-9));
      // panelFits 仍按「三列全显示要不要面板」算，关着预览的标题栏据此决定开关是否置灰
      expect(
        columns.panelFits,
        1200 >= conversationMinWidth + shellDividerWidth + previewMinWidth + shellDividerWidth + detailPanelLeastWidth,
      );
    });
  });

  group('shellColumnsLayout：会话列收起（默认）', () {
    test('侧栏只占机器人列宽：对话列比展开时多出会话列宽 + 分隔线', () {
      final expanded = shellColumnsLayout(
        1200,
        sidebarCollapsed: false,
        conversationColumnCollapsed: false,
        panelOpen: false,
        previewOpen: false,
        hasSession: true,
      );
      final folded = shellColumnsLayout(
        1200,
        sidebarCollapsed: false,
        conversationColumnCollapsed: true,
        panelOpen: false,
        previewOpen: false,
        hasSession: true,
      );
      expect(expanded.conversationWidth, 1200 - _sidebar);
      expect(folded.conversationWidth, 1200 - _collapsedSidebar);
      expect(folded.conversationWidth - expanded.conversationWidth, closeTo(sidebarWidth + shellDividerWidth, 1e-9));
    });

    test('1366 宽打开文件预览：会话列收起时三列也能并排，展开时面板放不下', () {
      final folded = shellColumnsLayout(
        1366,
        sidebarCollapsed: false,
        conversationColumnCollapsed: true,
        panelOpen: true,
        previewOpen: true,
        hasSession: true,
      );
      expect(folded.panelFits, isTrue);
      expect(folded.panelDocked, isTrue);
      expect(folded.conversationWidth, conversationMinWidth);
      expect(folded.previewWidth, previewMinWidth);
      expect(
        folded.conversationWidth + shellDividerWidth + folded.previewWidth + shellDividerWidth + folded.panelWidth,
        closeTo(1366 - _collapsedSidebar, 1e-9),
      );
      final expanded = shellColumnsLayout(
        1366,
        sidebarCollapsed: false,
        conversationColumnCollapsed: false,
        panelOpen: true,
        previewOpen: true,
        hasSession: true,
      );
      expect(expanded.panelFits, isFalse);
      expect(expanded.panelDocked, isFalse);
    });

    test('整条侧栏收起时，会话列开合不影响任何宽度', () {
      final folded = shellColumnsLayout(
        1200,
        sidebarCollapsed: true,
        conversationColumnCollapsed: true,
        panelOpen: true,
        previewOpen: false,
        hasSession: true,
      );
      final expanded = shellColumnsLayout(
        1200,
        sidebarCollapsed: true,
        conversationColumnCollapsed: false,
        panelOpen: true,
        previewOpen: false,
        hasSession: true,
      );
      expect(folded.conversationWidth, expanded.conversationWidth);
      expect(folded.panelDocked, expanded.panelDocked);
      expect(folded.panelWidth, expanded.panelWidth);
    });
  });
}
