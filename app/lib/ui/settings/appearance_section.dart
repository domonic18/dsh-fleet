import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../client/notifications.dart';
import '../../state/app_notifications.dart';
import '../../state/prefs.dart';

/// 设置页「外观」分区：字号档位（全局 textScaler）+ Enter 发送行为 + 桌面通知开关
class AppearanceSection extends ConsumerWidget {
  const AppearanceSection({super.key});

  void _notice(BuildContext context, String message) {
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(message)));
  }

  Future<void> _toggleNotify(BuildContext context, WidgetRef ref, bool value) async {
    final prefs = ref.read(prefsProvider.notifier);
    if (!value) {
      prefs.setNotifyEnabled(false);
      return;
    }
    final permission = ref.read(notificationPermissionProvider);
    if (permission == notificationUnsupported) {
      _notice(context, '当前环境不支持桌面通知');
      return;
    }
    if (permission == 'denied') {
      _notice(context, '通知权限已被拒绝，请在浏览器站点设置中允许');
      return;
    }
    final granted = permission == 'granted' || await ref.read(notificationPermissionProvider.notifier).request();
    if (!context.mounted) return;
    if (!granted) {
      _notice(context, '未获得通知权限');
      return;
    }
    prefs.setNotifyEnabled(true);
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final prefs = ref.watch(prefsProvider);
    final permission = ref.watch(notificationPermissionProvider);
    final notifySubtitle = switch (permission) {
      'granted' => '回合完成或等待审批时，页面在后台弹出系统通知',
      notificationUnsupported => '当前环境不支持桌面通知',
      _ => '开启时浏览器会请求通知权限',
    };
    return Align(
      alignment: Alignment.topCenter,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 760),
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(4, 8, 4, 8),
              child: Text('外观', style: theme.textTheme.titleLarge),
            ),
            Card(
              margin: EdgeInsets.zero,
              child: Column(
                children: [
                  const ListTile(
                    leading: Icon(Icons.text_fields),
                    title: Text('字号'),
                    subtitle: Text('S / M / L / XL，作用于全部文本与 Markdown'),
                  ),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
                    child: SegmentedButton<FontSizeOption>(
                      segments: [
                        for (final option in FontSizeOption.values) ButtonSegment(value: option, label: Text(option.label)),
                      ],
                      selected: {prefs.fontSize},
                      onSelectionChanged: (selection) => ref.read(prefsProvider.notifier).setFontSize(selection.first),
                    ),
                  ),
                  const Divider(height: 1),
                  SwitchListTile(
                    secondary: const Icon(Icons.keyboard_return),
                    title: const Text('Enter 发送'),
                    subtitle: const Text('关闭后 Enter 换行，Ctrl/⌘+Enter 发送'),
                    value: prefs.enterSends,
                    onChanged: (value) => ref.read(prefsProvider.notifier).setEnterSends(value),
                  ),
                  const Divider(height: 1),
                  SwitchListTile(
                    secondary: const Icon(Icons.notifications_outlined),
                    title: const Text('桌面通知'),
                    subtitle: Text(notifySubtitle),
                    value: prefs.notifyEnabled && permission == 'granted',
                    onChanged: (value) => _toggleNotify(context, ref, value),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
