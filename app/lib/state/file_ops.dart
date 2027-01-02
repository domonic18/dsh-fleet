import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../client/api.dart';
import '../client/fs_api.dart';
import 'file_preview.dart';
import 'file_tree.dart';

/// 文件树的变更动作：调接口 → 刷新目录与 git 状态 → 同步预览列。失败抛 ApiException，提示交给调用方
class FileOps {
  FileOps(this.ref, {JsonPost? post}) : _post = post ?? postJson;

  final Ref ref;
  final JsonPost _post;

  void _refresh(String root) {
    ref.invalidate(fileTreeProvider);
    ref.invalidate(gitStatusProvider(root));
  }

  /// 手动刷新 / 工具收尾后的重读：目录与 git 状态一起失效
  void refresh(String root) => _refresh(root);

  Future<String> create({
    required String root,
    required String parentPath,
    required String name,
    required bool dir,
  }) async {
    final path = await createEntry(
      _post,
      parentPath: parentPath,
      name: name,
      dir: dir,
      scope: ref.read(fsScopeProvider),
    );
    _refresh(root);
    return path;
  }

  Future<String> rename({required String root, required String path, required String name}) async {
    final target = await renameEntry(_post, path: path, name: name, scope: ref.read(fsScopeProvider));
    _refresh(root);
    ref.read(filePreviewProvider.notifier).renamed(path, target);
    return target;
  }

  Future<TrashTicket> delete({required String root, required String path}) async {
    final ticket = await deleteEntry(_post, path, scope: ref.read(fsScopeProvider));
    _refresh(root);
    ref.read(filePreviewProvider.notifier).removed(path);
    return ticket;
  }

  Future<void> restore({required String root, required TrashTicket ticket}) async {
    await restoreEntry(_post, ticket.token, scope: ref.read(fsScopeProvider));
    _refresh(root);
  }
}

final fileOpsProvider = Provider<FileOps>(FileOps.new);
