import '../client/dto.dart';

// 新建后没发过消息的空草稿（镜像服务端 purgeExpired 的空对话判定）：列表只显示选中的那个，切走即删
bool isEmptyDraft(ConversationRecord conversation) =>
    conversation.title.isEmpty && conversation.status == 'idle' && conversation.pinned != true;

// 目录路径归一去尾斜杠（根 / 除外）
String normalizeDirPath(String path) => path.length > 1 && path.endsWith('/') ? path.substring(0, path.length - 1) : path;

bool sameDirPath(String? a, String b) => a != null && normalizeDirPath(a) == normalizeDirPath(b);
