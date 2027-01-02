import 'package:material_ui/material_ui.dart';

import '../../../client/agents_api.dart' as agents_api;
import '../../../client/dto.dart';
import '../../../client/download.dart';
import '../../../state/conversation_export.dart';
import '../../../state/timeline.dart';
import '../../common/notices.dart';
import '../../common/widgets.dart' show statusLabel;
import 'detail_rows.dart';
import '../list_groups.dart';

// 详情与导出都走 GET 快照而非内存时间线：导出的是完整落盘转录，不受流式中间态影响
Future<void> showConversationDetailDialog(
  BuildContext context, {
  required ConversationRecord conversation,
  required CatalogItem? agent,
  required String? workspaceName,
  Future<Map<String, dynamic>> Function()? loadSnapshot,
}) {
  final load = loadSnapshot ?? (() => agents_api.fetchConversationSnapshot(conversation.id));
  return showDialog<void>(
    context: context,
    builder: (context) =>
        _DetailDialog(conversation: conversation, agent: agent, workspaceName: workspaceName, load: load),
  );
}

class _DetailDialog extends StatefulWidget {
  const _DetailDialog({
    required this.conversation,
    required this.agent,
    required this.workspaceName,
    required this.load,
  });

  final ConversationRecord conversation;
  final CatalogItem? agent;
  final String? workspaceName;
  final Future<Map<String, dynamic>> Function() load;

  @override
  State<_DetailDialog> createState() => _DetailDialogState();
}

class _DetailDialogState extends State<_DetailDialog> {
  // 只拉一次：详情展示与导出共用同一份快照
  late final _snapshot = widget.load();

  Future<void> _export(String extension, String mime, String Function(Map<String, dynamic> snapshot) render) async {
    try {
      downloadText(exportFileName(widget.conversation.title, extension), render(await _snapshot), mime: mime);
    } catch (error) {
      if (!mounted) return;
      showNotice(context, '导出失败：$error');
    }
  }

  @override
  Widget build(BuildContext context) {
    final conversation = widget.conversation;
    final agent = widget.agent;
    return AlertDialog(
      title: const Text('对话详情'),
      content: SizedBox(
        width: 460,
        child: FutureBuilder<Map<String, dynamic>>(
          future: _snapshot,
          builder: (context, snapshot) {
            if (snapshot.connectionState != ConnectionState.done) {
              return const Padding(
                padding: EdgeInsets.symmetric(vertical: 24),
                child: Center(child: CircularProgressIndicator()),
              );
            }
            if (snapshot.hasError) {
              return Text(
                '快照拉取失败：${snapshot.error}',
                style: TextStyle(fontSize: 13, color: Theme.of(context).colorScheme.error),
              );
            }
            return _buildBody(context, snapshot.data!);
          },
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('关闭')),
        TextButton.icon(
          onPressed: () => _export(
            'md',
            'text/markdown;charset=utf-8',
            (data) => exportMarkdown(
              conversation: conversation,
              entries: projectEvents(_events(data).map((record) => record['event'])).entries,
              agentLabel: agent?.label,
              workspaceName: widget.workspaceName,
              defaultModel: agent?.defaultModel,
              defaultPermissionMode: agent?.defaultPermissionMode,
            ),
          ),
          icon: const Icon(Icons.description_outlined, size: 18),
          label: const Text('导出 Markdown'),
        ),
        TextButton.icon(
          onPressed: () => _export('json', 'application/json;charset=utf-8', exportJson),
          icon: const Icon(Icons.data_object, size: 18),
          label: const Text('导出 JSON'),
        ),
      ],
    );
  }

  static List<Map<String, dynamic>> _events(Map<String, dynamic> snapshot) =>
      (snapshot['events'] as List? ?? const []).cast<Map<String, dynamic>>();

  Widget _buildBody(BuildContext context, Map<String, dynamic> snapshot) {
    final conversation = widget.conversation;
    final agent = widget.agent;
    final stats = summarizeEvents(_events(snapshot));
    final model = conversation.model ?? agent?.defaultModel ?? '默认';
    final permissionMode = conversation.permissionMode ?? agent?.defaultPermissionMode ?? '默认';
    return SingleChildScrollView(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(conversation.title.isEmpty ? '新对话' : conversation.title, style: Theme.of(context).textTheme.titleMedium),
          const SizedBox(height: 8),
          DetailRow(
            'Agent',
            agent?.label ?? conversation.agentId,
            hint: conversation.kind == conversation.agentId
                ? conversation.agentId
                : '${conversation.kind} · ${conversation.agentId}',
          ),
          DetailRow('机器人', widget.workspaceName ?? conversation.workspaceId, hint: conversation.workspaceId),
          DetailRow('模型', model, hint: conversation.resolvedModel == null ? null : '实际 ${conversation.resolvedModel}'),
          DetailRow('权限模式', permissionMode),
          DetailRow('状态', statusLabel(conversation.status)),
          DetailRow('创建时间', formatIsoTime(conversation.createdAt)),
          DetailRow('更新时间', formatIsoTime(conversation.updatedAt)),
          DetailRow('对话 ID', conversation.id, selectable: true),
          const Divider(height: 24),
          DetailCounts(turns: stats.turns, tools: stats.tools, approvals: stats.approvals, questions: stats.questions),
        ],
      ),
    );
  }
}
