import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../client/attachment_api.dart';
import '../client/dto.dart';
import '../client/file_picker.dart';

/// 输入区的待发附件：选中即上传暂存，移除即删服务端文件，发送成功才清空
class PendingAttachments {
  const PendingAttachments({this.items = const [], this.uploading = false});

  final List<AttachmentMeta> items;
  final bool uploading;
}

class PendingAttachmentsController extends Notifier<PendingAttachments> {
  PendingAttachmentsController(this.conversationId);

  final String conversationId;

  @override
  PendingAttachments build() => const PendingAttachments();

  // 失败抛出由调用方提示；已传上的仍留在待发区
  Future<void> attach() async => attachFiles(await pickFiles());

  // 附件来源：选文件、粘贴剪贴板
  Future<void> attachFiles(List<PickedFile> files) async {
    state = PendingAttachments(items: state.items, uploading: true);
    try {
      for (final file in files) {
        final uploaded = await uploadAttachment(conversationId, file);
        if (!ref.mounted) return;
        state = PendingAttachments(items: [...state.items, uploaded], uploading: true);
      }
    } finally {
      if (ref.mounted) state = PendingAttachments(items: state.items);
    }
  }

  Future<void> remove(AttachmentMeta attachment) async {
    state = PendingAttachments(items: state.items.where((item) => item.id != attachment.id).toList());
    await removeAttachment(conversationId, attachment.id);
  }

  // 发送成功才清待发区：失败时附件仍在暂存，用户可直接重试
  void clear() {
    if (ref.mounted) state = const PendingAttachments();
  }
}

// 待发区按会话留着：切走再回来附件还在（文件已在服务端暂存，移除或发送才清）
final pendingAttachmentsProvider = NotifierProvider.family<PendingAttachmentsController, PendingAttachments, String>(
  PendingAttachmentsController.new,
);
