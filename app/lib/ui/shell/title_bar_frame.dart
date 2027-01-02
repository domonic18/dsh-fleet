import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../state/detail_panel.dart';
import '../../state/file_preview.dart';
import '../../state/shell_nav.dart';
import '../common/panel_toggle.dart';
import 'sidebar_frame.dart';

const tabMaxWidth = 520.0;

String? nonEmpty(String? value) => value == null || value.isEmpty ? null : value;

/// 标题胶囊 + 新建对话钮靠左（胶囊限宽截断），右侧动作靠右
class StripFrame extends StatelessWidget {
  const StripFrame({required this.tab, required this.actions, super.key});

  final Widget tab;
  final List<Widget> actions;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Expanded(
          child: Align(
            alignment: Alignment.centerLeft,
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                // 段被压窄（窗口小 + 两列侧栏）时胶囊跟着收短截断，别撑出段外
                Flexible(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: tabMaxWidth),
                    child: tab,
                  ),
                ),
                const SizedBox(width: 8),
                const NewChatButton(),
              ],
            ),
          ),
        ),
        ...actions,
      ],
    );
  }
}

class NewChatButton extends ConsumerWidget {
  const NewChatButton({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return SidebarIconButton(
      icon: Icons.add_rounded,
      tooltip: '新建对话',
      onPressed: () => ref.read(newChatRequestProvider.notifier).request(),
    );
  }
}

// 面板开着且放得下时它停靠，关闭钮在标题栏右段（DetailPanelHeader），内容标题栏不再放开关；
// 窗口放不下时开关保留但置灰，点得动却什么都不发生会让人以为坏了
class PanelToggle extends ConsumerWidget {
  const PanelToggle({required this.fits, super.key});

  final bool fits;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final open = ref.watch(detailPanelProvider.select((panel) => panel.open));
    if (open && fits) return const SizedBox.shrink();
    final previewOpen = ref.watch(activeFilePreviewProvider) != null;
    final narrow = previewOpen ? '文件预览打开时放不下对话详情面板' : '窗口太窄';
    return PanelToggleButton(
      side: PanelSide.right,
      tooltip: switch ((fits, open)) {
        (false, true) => previewOpen ? '$narrow，已隐藏' : '窗口太窄，对话详情面板已隐藏',
        (false, false) => '$narrow，无法显示对话详情面板',
        _ => '对话详情面板',
      },
      onPressed: fits ? () => ref.read(detailPanelProvider.notifier).toggle() : null,
    );
  }
}

Widget sessionMenu({
  required String deleteLabel,
  required VoidCallback onRename,
  required VoidCallback onDetail,
  required VoidCallback onDelete,
  // IM 绑定入口：只有外部 Agent 对话有（DSH 会话 v1 不支持）
  VoidCallback? onImPair,
}) {
  return PopupMenuButton<String>(
    tooltip: '对话操作',
    iconSize: 18,
    padding: EdgeInsets.zero,
    style: compactMenuButtonStyle,
    onSelected: (action) {
      if (action == 'rename') onRename();
      if (action == 'detail') onDetail();
      if (action == 'delete') onDelete();
      if (action == 'imPair') onImPair?.call();
    },
    itemBuilder: (context) => [
      const PopupMenuItem(value: 'rename', child: Text('重命名')),
      const PopupMenuItem(value: 'detail', child: Text('详情')),
      if (onImPair != null) const PopupMenuItem(value: 'imPair', child: Text('绑定飞书')),
      PopupMenuItem(value: 'delete', child: Text(deleteLabel)),
    ],
  );
}
