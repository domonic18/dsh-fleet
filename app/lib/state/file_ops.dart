import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../client/api.dart';
import '../client/file_api.dart';
import 'file_preview.dart';
import 'file_tree.dart';

typedef PostJson = Future<Map<String, dynamic>> Function(String path, Map<String, dynamic> body);

/// 文件树的变更动作：调接口 → 刷新目录与 git 状态 → 同步预览列。失败抛 ApiException，提示交给调用方
class FileOps {
  FileOps(this.ref, {PostJson? post}) : _post = post ?? postJson;

  final Ref ref;
  final PostJson _post;

  void _refresh(String root) {
    ref.invalidate(fileTreeProvider);
    ref.invalidate(gitStatusProvider(root));
  }

  /// 手动刷新 / 工具收尾后的重读：目录与 git 状态一起失效
  void refresh(String root) => _refresh(root);

  Future<String> create({required String root, required String parentPath, required String name, required bool dir}) async {
    final parent = parentPath == '/' ? '' : parentPath;
    final path = (await _post('/api/agents/fs/create', {'path': '$parent/$name', 'kind': dir ? 'dir' : 'file'}))['path'] as String;
    _refresh(root);
    return path;
  }

  Future<String> rename({required String root, required String path, required String name}) async {
    final target = (await _post('/api/agents/fs/rename', {'path': path, 'name': name}))['path'] as String;
    _refresh(root);
    ref.read(filePreviewProvider.notifier).renamed(path, target);
    return target;
  }

  Future<TrashTicket> delete({required String root, required String path}) async {
    final map = await _post('/api/agents/fs/delete', {'path': path});
    final ticket = (token: map['token'] as String, path: map['path'] as String);
    _refresh(root);
    ref.read(filePreviewProvider.notifier).removed(path);
    return ticket;
  }

  Future<void> restore({required String root, required TrashTicket ticket}) async {
    await _post('/api/agents/fs/restore', {'token': ticket.token});
    _refresh(root);
  }
}

final fileOpsProvider = Provider<FileOps>(FileOps.new);
