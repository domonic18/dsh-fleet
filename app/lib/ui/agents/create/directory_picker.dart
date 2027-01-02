import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../client/dto_file_tree.dart';
import '../../../state/file_tree.dart';
import '../../common/fleet_dialog.dart';
import '../list_groups.dart';

const _maxRecentShortcuts = 4;

/// 目录选择弹窗：快捷位置（主目录 / 最近使用）+ 可手动输入的路径栏 + 逐级浏览；返回所选绝对路径，null = 取消
Future<String?> showDirectoryPickerDialog(
  BuildContext context, {
  required String home,
  String initialPath = '',
  List<String> recentPaths = const [],
  String title = '选择工作目录',
  String? deviceId,
}) {
  return showDialog<String>(
    context: context,
    builder: (context) => _DirectoryPickerDialog(
      home: home,
      initialPath: initialPath,
      recentPaths: recentPaths,
      title: title,
      deviceId: deviceId,
    ),
  );
}

class _DirectoryPickerDialog extends ConsumerStatefulWidget {
  const _DirectoryPickerDialog({
    required this.home,
    required this.initialPath,
    required this.recentPaths,
    required this.title,
    this.deviceId,
  });

  final String home;
  final String initialPath;
  final List<String> recentPaths;
  final String title;
  // M5：非空 = 浏览远端设备目录（home / initialPath 可以是 ~/ 前缀，由远端 runner 展开）
  final String? deviceId;

  @override
  ConsumerState<_DirectoryPickerDialog> createState() => _DirectoryPickerDialogState();
}

class _DirectoryPickerDialogState extends ConsumerState<_DirectoryPickerDialog> {
  late final _pathController = TextEditingController(text: _initialPath);
  late String _path = _initialPath;

  String get _initialPath {
    final initial = normalizeDirPath(widget.initialPath.trim());
    return initial.isEmpty ? normalizeDirPath(widget.home) : initial;
  }

  List<(String, String)> get _shortcuts {
    final home = normalizeDirPath(widget.home);
    final seen = <String>{home};
    final items = <(String, String)>[(widget.deviceId == null ? '主目录' : '默认目录', home)];
    for (final path in widget.recentPaths.take(_maxRecentShortcuts)) {
      final normalized = normalizeDirPath(path.trim());
      if (normalized.isEmpty || !seen.add(normalized)) continue;
      items.add((abbreviateDir(normalized, home), normalized));
    }
    return items;
  }

  @override
  void dispose() {
    _pathController.dispose();
    super.dispose();
  }

  void _go(String path) {
    final next = normalizeDirPath(path.trim());
    if (next.isEmpty) return;
    setState(() {
      _path = next;
      _pathController.value = TextEditingValue(
        text: next,
        selection: TextSelection.collapsed(offset: next.length),
      );
    });
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final listing = ref.watch(fsListProvider((path: _path, deviceId: widget.deviceId)));
    return FleetDialog(
      title: widget.title,
      actions: [
        const DialogCancelButton(),
        DialogPrimaryButton(
          label: '选择此目录',
          onPressed: listing.hasValue ? () => Navigator.of(context).pop(listing.value?.path ?? _path) : null,
        ),
      ],
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final (label, path) in _shortcuts)
                ActionChip(
                  avatar: const Icon(Icons.folder_outlined, size: 16),
                  label: Text(label),
                  visualDensity: VisualDensity.compact,
                  onPressed: () => _go(path),
                ),
            ],
          ),
          const SizedBox(height: 12),
          FieldBlock(
            label: '路径',
            child: TextField(
              controller: _pathController,
              style: TextStyle(fontFamily: 'monospace', fontSize: 13, color: scheme.onSurface),
              decoration: InputDecoration(
                hintText: '绝对路径',
                suffixIcon: IconButton(
                  tooltip: '前往',
                  icon: const Icon(Icons.arrow_forward, size: 18),
                  onPressed: () => _go(_pathController.text),
                ),
              ),
              onSubmitted: _go,
            ),
          ),
          const SizedBox(height: 12),
          SizedBox(height: 300, child: _buildListing(context, listing)),
        ],
      ),
    );
  }

  Widget _buildListing(BuildContext context, AsyncValue<DirListing> listing) {
    final scheme = Theme.of(context).colorScheme;
    return Material(
      color: scheme.surfaceContainerHigh.withValues(alpha: 0.45),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: BorderSide(color: scheme.outlineVariant),
      ),
      clipBehavior: Clip.antiAlias,
      child: listing.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (error, _) => Center(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  '目录读取失败：$error',
                  textAlign: TextAlign.center,
                  style: TextStyle(fontSize: 12.5, color: scheme.onSurfaceVariant),
                ),
                TextButton(
                  onPressed: () => ref.invalidate(fsListProvider((path: _path, deviceId: widget.deviceId))),
                  child: const Text('重试'),
                ),
              ],
            ),
          ),
        ),
        data: (data) => Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 6, 6, 0),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      data.path,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontFamily: 'monospace', fontSize: 12, color: scheme.onSurfaceVariant),
                    ),
                  ),
                  if (data.parent != null)
                    TextButton.icon(
                      onPressed: () => _go(data.parent!),
                      icon: const Icon(Icons.arrow_upward, size: 15),
                      label: const Text('上级'),
                    ),
                ],
              ),
            ),
            Expanded(
              child: data.dirs.isEmpty
                  ? Center(
                      child: Text('没有子目录', style: TextStyle(fontSize: 12.5, color: scheme.onSurfaceVariant)),
                    )
                  : ListView(
                      padding: const EdgeInsets.fromLTRB(4, 0, 4, 6),
                      children: [
                        for (final dir in data.dirs)
                          ListTile(
                            dense: true,
                            leading: const Icon(Icons.folder_outlined, size: 18),
                            title: Text(
                              dir.name,
                              style: const TextStyle(fontSize: 13),
                              overflow: TextOverflow.ellipsis,
                            ),
                            onTap: () => _go(dir.path),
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
