import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../client/dto.dart';
import '../../../client/api.dart';
import '../../../state/agent_install.dart';
import '../../common/notices.dart';

// 一键安装无确认：只有钉版本 npm 包一种形态、从不跑脚本；结果走 snackbar，失败原因附在文案里
Future<bool> installAgentWithNotice(BuildContext context, WidgetRef ref, CatalogItem item) async {
  final messenger = ScaffoldMessenger.maybeOf(context);
  void notice(String text) {
    if (messenger != null && messenger.mounted) messenger.showNotice(text);
  }

  final notifier = ref.read(agentInstallsProvider.notifier);
  if (notifier.isRunning(item.id)) {
    notice('「${item.label}」正在安装中…');
    return false;
  }
  notice('开始安装「${item.label}」…');
  try {
    final error = await notifier.install(item.id);
    notice(error == null ? '「${item.label}」安装完成，可以直接使用了' : '「${item.label}」安装失败：$error');
    return error == null;
  } on ApiException catch (error) {
    notice('「${item.label}」无法安装：${error.message}');
    return false;
  }
}

// Agent 配置行尾的安装态：进行中 spinner（tooltip 为最新进度行）/ 失败可点开日志
class InstallProgressGlyph extends ConsumerWidget {
  const InstallProgressGlyph({super.key, required this.agentId, required this.label, required this.progress});

  final String agentId;
  final String label;
  final AgentInstallProgress? progress;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final progress = this.progress;
    if (progress == null) return const SizedBox.shrink();
    if (progress.running) {
      return Tooltip(
        message: progress.latestLine ?? '正在安装…',
        child: SizedBox(
          width: 16,
          height: 16,
          child: CircularProgressIndicator(strokeWidth: 2, color: Theme.of(context).colorScheme.primary),
        ),
      );
    }
    final scheme = Theme.of(context).colorScheme;
    return IconButton(
      tooltip: '安装日志',
      icon: Icon(Icons.error_outline, color: scheme.error),
      onPressed: () => showDialog<void>(
        context: context,
        builder: (context) => AlertDialog(
          title: Text('「$label」安装日志'),
          content: SingleChildScrollView(
            child: SelectableText(progress.lines.isEmpty ? (progress.error ?? '安装失败') : progress.lines.join('\n')),
          ),
          actions: [
            TextButton(
              onPressed: () {
                Navigator.of(context).pop();
                ref.read(agentInstallsProvider.notifier).dismiss(agentId);
              },
              child: const Text('关闭'),
            ),
          ],
        ),
      ),
    );
  }
}
