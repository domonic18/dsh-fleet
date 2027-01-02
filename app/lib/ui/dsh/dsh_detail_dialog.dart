import 'package:material_ui/material_ui.dart';

import '../../client/dto.dart';
import '../../state/detail_data.dart';
import '../../state/dsh_projection.dart';
import '../agents/detail/detail_rows.dart';
import '../agents/list_groups.dart';
import '../common/widgets.dart';
import 'dsh_picker_labels.dart';

Future<void> showDshDetailDialog(
  BuildContext context, {
  required String sessionId,
  required DshProjection projection,
  required DetailData data,
  required String modelLabel,
  required String effortLabel,
  required String permissionLabel,
}) {
  final theme = Theme.of(context);
  return showDialog<void>(
    context: context,
    builder: (context) => AlertDialog(
      title: const Text('会话详情'),
      content: SizedBox(
        width: 460,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                projection.title?.isNotEmpty == true ? projection.title! : shortSessionId(sessionId),
                style: theme.textTheme.titleMedium,
              ),
              const SizedBox(height: 8),
              DetailRow('模型', modelLabel),
              DetailRow('思考深度', effortLabel),
              DetailRow('权限模式', permissionLabel),
              DetailRow('工作目录', projection.workingDirectory ?? '引擎默认目录'),
              DetailRow('状态', statusLabel(ConversationStatus.ofRunning(projection.running))),
              DetailRow('创建时间', formatDshTime(projection.createdAtMs)),
              DetailRow('更新时间', formatDshTime(projection.updatedAtMs)),
              DetailRow('会话 ID', sessionId, selectable: true),
              const Divider(height: 24),
              DetailCounts(turns: data.turns, tools: data.tools, approvals: data.approvals, questions: data.questions),
            ],
          ),
        ),
      ),
      actions: [TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('关闭'))],
    ),
  );
}
