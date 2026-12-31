import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../client/prefs.dart';

const _fontSizeKey = 'fleet.fontSize';
const _enterSendsKey = 'fleet.enterSends';
const _notifyKey = 'fleet.notifyEnabled';
const _sidebarCollapsedKey = 'fleet.sidebarCollapsed';
const _conversationColumnCollapsedKey = 'fleet.conversationColumnCollapsed';
const _detailPanelOpenKey = 'fleet.detailPanelOpen';
const _detailPanelTabKey = 'fleet.detailPanelTab';

// 字号档位：倍率走全局 textScaler（MaterialApp.builder），Markdown 与代码块一并缩放
enum FontSizeOption {
  small('S', 0.9),
  medium('M', 1.0),
  large('L', 1.15),
  xlarge('XL', 1.3);

  const FontSizeOption(this.label, this.scale);

  final String label;
  final double scale;
}

class PrefsState {
  const PrefsState({
    this.fontSize = FontSizeOption.medium,
    this.enterSends = true,
    this.notifyEnabled = false,
    this.sidebarCollapsed = false,
    this.conversationColumnCollapsed = true,
    this.detailPanelOpen = true,
    this.detailPanelTab = '',
  });

  final FontSizeOption fontSize;
  final bool enterSends;
  final bool notifyEnabled;
  // 主侧栏（机器人列表 / 设置分区菜单）收起态，跨页面、跨刷新记住
  final bool sidebarCollapsed;
  // 工作台侧栏的会话列（第二列）收起态：默认收起，展开后跨刷新记住
  final bool conversationColumnCollapsed;
  // 右侧对话详情面板默认展开；开合与所在 tab（空串 = 信息页）跨刷新记住
  final bool detailPanelOpen;
  final String detailPanelTab;

  PrefsState copyWith({
    FontSizeOption? fontSize,
    bool? enterSends,
    bool? notifyEnabled,
    bool? sidebarCollapsed,
    bool? conversationColumnCollapsed,
    bool? detailPanelOpen,
    String? detailPanelTab,
  }) => PrefsState(
    fontSize: fontSize ?? this.fontSize,
    enterSends: enterSends ?? this.enterSends,
    notifyEnabled: notifyEnabled ?? this.notifyEnabled,
    sidebarCollapsed: sidebarCollapsed ?? this.sidebarCollapsed,
    conversationColumnCollapsed: conversationColumnCollapsed ?? this.conversationColumnCollapsed,
    detailPanelOpen: detailPanelOpen ?? this.detailPanelOpen,
    detailPanelTab: detailPanelTab ?? this.detailPanelTab,
  );
}

class PrefsController extends Notifier<PrefsState> {
  @override
  PrefsState build() => PrefsState(
    fontSize: _readFontSize(),
    enterSends: readPref(_enterSendsKey) != '0',
    notifyEnabled: readPref(_notifyKey) == '1',
    sidebarCollapsed: readPref(_sidebarCollapsedKey) == '1',
    conversationColumnCollapsed: readPref(_conversationColumnCollapsedKey) != '0',
    detailPanelOpen: readPref(_detailPanelOpenKey) != '0',
    detailPanelTab: readPref(_detailPanelTabKey) ?? '',
  );

  static FontSizeOption _readFontSize() {
    final raw = readPref(_fontSizeKey);
    return FontSizeOption.values.where((option) => option.name == raw).firstOrNull ?? FontSizeOption.medium;
  }

  void setFontSize(FontSizeOption option) {
    writePref(_fontSizeKey, option.name);
    state = state.copyWith(fontSize: option);
  }

  void setEnterSends(bool value) {
    writePref(_enterSendsKey, value ? '1' : '0');
    state = state.copyWith(enterSends: value);
  }

  void setNotifyEnabled(bool value) {
    writePref(_notifyKey, value ? '1' : '0');
    state = state.copyWith(notifyEnabled: value);
  }

  void toggleSidebarCollapsed() {
    final value = !state.sidebarCollapsed;
    writePref(_sidebarCollapsedKey, value ? '1' : '0');
    state = state.copyWith(sidebarCollapsed: value);
  }

  void toggleConversationColumnCollapsed() {
    final value = !state.conversationColumnCollapsed;
    writePref(_conversationColumnCollapsedKey, value ? '1' : '0');
    state = state.copyWith(conversationColumnCollapsed: value);
  }

  void setDetailPanelOpen(bool value) {
    writePref(_detailPanelOpenKey, value ? '1' : '0');
    state = state.copyWith(detailPanelOpen: value);
  }

  void setDetailPanelTab(String tab) {
    writePref(_detailPanelTabKey, tab);
    state = state.copyWith(detailPanelTab: tab);
  }
}

final prefsProvider = NotifierProvider<PrefsController, PrefsState>(PrefsController.new);
