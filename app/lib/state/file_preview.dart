import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../client/api.dart';
import '../client/dto_file_tree.dart';
import '../client/file_api.dart';
import 'file_tree.dart';
import 'list_rules.dart';
import 'session_workspace.dart';

/// 文件预览列的状态：一次只预览一个文件；workspacePath 是它所属的机器人目录
class FilePreviewState {
  const FilePreviewState({this.workspacePath, this.path, this.source = false});

  final String? workspacePath;
  final String? path;
  // markdown 显示源码而非渲染结果
  final bool source;

  FilePreviewState copyWith({String? workspacePath, String? path, bool? source}) =>
      FilePreviewState(workspacePath: workspacePath ?? this.workspacePath, path: path ?? this.path, source: source ?? this.source);
}

class FilePreviewController extends Notifier<FilePreviewState> {
  @override
  FilePreviewState build() => const FilePreviewState();

  void open({required String workspacePath, required String path}) =>
      state = FilePreviewState(workspacePath: workspacePath, path: path);

  void close() => state = const FilePreviewState();

  void toggleSource() => state = state.copyWith(source: !state.source);

  void renamed(String from, String to) {
    final open = state.path;
    if (open == null) return;
    if (open == from) {
      state = state.copyWith(path: to);
    } else if (open.startsWith('$from/')) {
      state = state.copyWith(path: '$to${open.substring(from.length)}');
    }
  }

  // 删掉的可能是目录，其下正在预览的文件一并关掉
  void removed(String path) {
    final open = state.path;
    if (open != null && (open == path || open.startsWith('$path/'))) close();
  }
}

final filePreviewProvider = NotifierProvider<FilePreviewController, FilePreviewState>(FilePreviewController.new);

/// 预览只在它所属的机器人目录仍是当前会话的工作目录时显示：切到别的机器人收起，切回来还在
final activeFilePreviewProvider = Provider<FilePreviewState?>((ref) {
  final preview = ref.watch(filePreviewProvider);
  final workspacePath = preview.workspacePath;
  if (preview.path == null || workspacePath == null) return null;
  final workspace = ref.watch(sessionWorkspaceProvider.select((session) => session?.path));
  return sameDirPath(workspacePath, workspace ?? '') ? preview : null;
});

/// markdown 里的相对图片地址 → 工作区图片接口地址；外链与绝对地址不给（null，界面显示占位）
String? fileImageUrl(String directory, String url) {
  final path = resolveRelativePath(directory, url);
  return path == null ? null : fileUrl(path);
}

/// 文件内容：按路径缓存；工具收尾或手动刷新后 invalidate 重读
final fileContentProvider = FutureProvider.autoDispose.family<FileContent, String>((ref, path) async {
  final raw = (await postJson('/api/agents/fs/read', {'path': path}))['file'];
  if (raw is! Map<String, dynamic>) throw const ApiException(0, '响应缺少文件内容');
  return FileContent.fromJson(raw);
});
