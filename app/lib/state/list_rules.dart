import '../client/dto.dart';

// 新建后没发过消息的空草稿（镜像服务端 purgeExpired 的空对话判定）：列表只显示选中的那个，切走即删
bool isEmptyDraft(ConversationRecord conversation) =>
    conversation.title.isEmpty && conversation.status == ConversationStatus.idle && conversation.pinned != true;

// 目录路径归一去尾斜杠（根 / 除外）
String normalizeDirPath(String path) =>
    path.length > 1 && path.endsWith('/') ? path.substring(0, path.length - 1) : path;

bool sameDirPath(String? a, String? b) => a != null && b != null && normalizeDirPath(a) == normalizeDirPath(b);

/// 目录是否属于这个机器人：机器人路径可能经符号链接登记，引擎回报的会话目录却是真实路径，两者都认
bool ownsDirectory(WorkspaceRecord workspace, String? directory) =>
    directory != null && (sameDirPath(directory, workspace.path) || sameDirPath(directory, workspace.realPath));

List<SessionSummary> sessionsOfWorkspace(Iterable<SessionSummary> sessions, WorkspaceRecord workspace) =>
    sessions.where((session) => ownsDirectory(workspace, session.cwd)).toList();

// DSH 会话列表标题：有名字用名字，否则回落短 sessionId（去 session- 前缀取 12 字符）
String shortSessionId(String id) {
  final trimmed = id.startsWith('session-') ? id.substring(8) : id;
  return trimmed.length > 12 ? trimmed.substring(0, 12) : trimmed;
}

String sessionTitle(SessionSummary session) {
  final title = session.title;
  return title == null || title.isEmpty ? shortSessionId(session.sessionId) : title;
}
