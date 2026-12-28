import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../client/api.dart';
import '../../client/dto.dart';
import '../../state/dsh_state.dart';
import '../common/guard.dart';
import 'dialogs.dart';
import 'list_groups.dart';

// 与宿主标题上限一致（超出宿主会静默截断，服务端也会 400）
const _maxSessionTitle = 80;

Future<void> renameSessionFlow(BuildContext context, WidgetRef ref, SessionSummary session) async {
  final current = session.title ?? '';
  final title = await showRenameDialog(context, current, title: '重命名会话', maxLength: _maxSessionTitle);
  if (title == null || title.isEmpty || title == current) return;
  if (!context.mounted) return;
  await guardApi(context, () => ref.read(dshSessionsProvider.notifier).renameSession(session.sessionId, title));
}

// 归档后列表即不可见，撤销窗是唯一入口：SnackBar 给 5s；撤销回调跑在 SnackBar 里，容器与 messenger 先抓住
Future<void> archiveSessionFlow(BuildContext context, WidgetRef ref, SessionSummary session) async {
  final confirmed = await confirmArchiveSession(context, session);
  if (!confirmed || !context.mounted) return;
  final container = ProviderScope.containerOf(context, listen: false);
  final messenger = ScaffoldMessenger.of(context);
  await guardApi(context, () async {
    await ref.read(dshSessionsProvider.notifier).archiveSession(session.sessionId);
    messenger.showSnackBar(
      SnackBar(
        content: Text('已归档「${sessionTitle(session)}」'),
        duration: const Duration(seconds: 5),
        action: SnackBarAction(
          label: '撤销',
          onPressed: () async {
            try {
              await container.read(dshSessionsProvider.notifier).unarchiveSession(session.sessionId);
            } on ApiException catch (error) {
              messenger.showSnackBar(SnackBar(content: Text(error.message)));
            }
          },
        ),
      ),
    );
  });
}
