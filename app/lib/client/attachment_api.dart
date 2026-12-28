import 'dart:convert';

import 'api.dart';
import 'dto.dart';
import 'file_picker.dart' show PickedFile;

// 附件接口：上传走 base64 JSON（服务端限 28MB 请求体），内容经 GET 路由按 id 回取
Future<AttachmentMeta> uploadAttachment(String conversationId, PickedFile file) async {
  final body = await postJson('/api/agents/attachment/upload', {
    'conversationId': conversationId,
    'name': file.name,
    'mimeType': file.mimeType,
    'data': base64Encode(file.bytes),
  });
  return AttachmentMeta.fromJson(body['attachment'] as Map<String, dynamic>);
}

Future<void> removeAttachment(String conversationId, String id) =>
    postJson('/api/agents/attachment/remove', {'conversationId': conversationId, 'id': id});

String attachmentUrl(String conversationId, String id) =>
    '/api/agents/attachment?conversationId=${Uri.encodeQueryComponent(conversationId)}&id=${Uri.encodeQueryComponent(id)}';
