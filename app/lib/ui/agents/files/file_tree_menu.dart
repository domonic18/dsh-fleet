import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../client/api.dart';
import '../../../state/file_ops.dart';
import '../../../state/file_tree.dart';
import '../../common/guard.dart';
import '../../common/notices.dart';

/// 文件树右键菜单的动作（顺序与分组参考 orca 文件浏览器的行菜单）
enum FileTreeAction { newFile, newFolder, copyPath, copyRelativePath, viewDiff, rename, delete }

const fileTreeMenuWidth = 240.0;
const _itemHeight = 34.0;

PopupMenuItem<FileTreeAction> _item(FileTreeAction action, IconData icon, String label, {bool destructive = false}) {
  return PopupMenuItem<FileTreeAction>(
    value: action,
    height: _itemHeight,
    child: Builder(
      builder: (context) {
        final color = destructive ? Theme.of(context).colorScheme.error : null;
        return Row(
          children: [
            Icon(icon, size: 16, color: color ?? Theme.of(context).colorScheme.onSurfaceVariant),
            const SizedBox(width: 10),
            Text(label, style: color == null ? null : TextStyle(color: color)),
          ],
        );
      },
    ),
  );
}

RelativeRect _at(BuildContext context, Offset position) {
  final overlay = Overlay.of(context).context.findRenderObject() as RenderBox;
  return RelativeRect.fromRect(Rect.fromPoints(position, position), Offset.zero & overlay.size);
}

/// 文件行右键菜单；canViewDiff = 该文件在本会话里有 Agent 改动
Future<FileTreeAction?> showFileTreeMenu(BuildContext context, {required Offset position, bool canViewDiff = false}) {
  return showMenu<FileTreeAction>(
    context: context,
    position: _at(context, position),
    constraints: const BoxConstraints(minWidth: fileTreeMenuWidth),
    items: [
      _item(FileTreeAction.newFile, Icons.note_add_outlined, '新文件'),
      _item(FileTreeAction.newFolder, Icons.create_new_folder_outlined, '新建文件夹'),
      const PopupMenuDivider(),
      _item(FileTreeAction.copyPath, Icons.copy_outlined, '复制路径'),
      _item(FileTreeAction.copyRelativePath, Icons.copy_outlined, '复制相对路径'),
      if (canViewDiff) _item(FileTreeAction.viewDiff, Icons.difference_outlined, '查看本会话改动'),
      const PopupMenuDivider(),
      _item(FileTreeAction.rename, Icons.edit_outlined, '重命名'),
      _item(FileTreeAction.delete, Icons.delete_outlined, '删除', destructive: true),
    ],
  );
}

/// 树的空白处右键：只能往根目录里新建
Future<FileTreeAction?> showFileTreeBackgroundMenu(BuildContext context, {required Offset position}) {
  return showMenu<FileTreeAction>(
    context: context,
    position: _at(context, position),
    constraints: const BoxConstraints(minWidth: fileTreeMenuWidth),
    items: [
      _item(FileTreeAction.newFile, Icons.note_add_outlined, '新文件'),
      _item(FileTreeAction.newFolder, Icons.create_new_folder_outlined, '新建文件夹'),
    ],
  );
}

Future<void> copyToClipboard(BuildContext context, String text, String notice) async {
  try {
    await Clipboard.setData(ClipboardData(text: text));
  } catch (_) {
    if (context.mounted) showNotice(context, '复制失败');
    return;
  }
  if (context.mounted) showNotice(context, notice);
}

/// 删除 = 移进回收站并给撤销窗（对齐 orca：进回收站不弹确认）
Future<void> deleteFileEntryFlow(
  BuildContext context,
  WidgetRef ref, {
  required String root,
  required String path,
}) async {
  try {
    final ticket = await ref.read(fileOpsProvider).delete(root: root, path: path);
    if (!context.mounted) return;
    ScaffoldMessenger.maybeOf(context)?.showUndoNotice(
      '已删除 ${baseName(path)}',
      onUndo: () => guardApi(context, () => ref.read(fileOpsProvider).restore(root: root, ticket: ticket)),
    );
  } on ApiException catch (error) {
    if (context.mounted) showNotice(context, error.message);
  }
}
