import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../client/dto.dart';
import '../../state/agent_models.dart';
import 'anchored_picker.dart';

// 返回 null = 取消，'' = 恢复默认，其余 = 模型 id 或自定义名
Future<String?> showModelPicker(BuildContext context, {required Rect anchor, required CatalogItem agent, required String? current}) {
  return showAnchoredPicker<String>(context, anchor: anchor, title: '模型', children: [_ModelOptions(agent: agent, current: current)]);
}

Future<String?> _showCustomModelDialog(BuildContext context, String? current) async {
  final controller = TextEditingController(text: current ?? '');
  final result = await showDialog<String>(
    context: context,
    builder: (context) => AlertDialog(
      title: const Text('自定义模型'),
      content: TextField(
        controller: controller,
        autofocus: true,
        decoration: const InputDecoration(labelText: '模型名'),
        onSubmitted: (value) => Navigator.of(context).pop(value.trim()),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('取消')),
        FilledButton(
          onPressed: () => Navigator.of(context).pop(controller.text.trim()),
          child: const Text('保存'),
        ),
      ],
    ),
  );
  controller.dispose();
  return result == null || result.isEmpty ? null : result;
}

class _ModelOptions extends ConsumerWidget {
  const _ModelOptions({required this.agent, required this.current});

  final CatalogItem agent;
  final String? current;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final models = ref.watch(agentModelsProvider(agent.id));
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        DefaultTile(
          icon: Icons.memory_outlined,
          current: current,
          fallback: agent.defaultModel,
          onTap: () => Navigator.of(context).pop(''),
        ),
        models.when(
          loading: () => const Padding(
            padding: EdgeInsets.symmetric(vertical: 12),
            child: Center(child: SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2))),
          ),
          error: (_, _) => ListTile(
            dense: true,
            leading: const Icon(Icons.cloud_off, size: 18),
            title: const Text('目录拉取失败', style: TextStyle(fontSize: 13)),
            trailing: TextButton(
              onPressed: () => ref.invalidate(agentModelsProvider(agent.id)),
              child: const Text('重试'),
            ),
          ),
          data: (items) => Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              for (final model in items)
                ListTile(
                  dense: true,
                  leading: const Icon(Icons.memory_outlined, size: 18),
                  title: Text(model.label ?? model.id, style: const TextStyle(fontSize: 13)),
                  subtitle: model.label == null ? null : Text(model.id, style: const TextStyle(fontSize: 11)),
                  trailing: current == model.id ? const Icon(Icons.check, size: 16) : null,
                  onTap: () => Navigator.of(context).pop(model.id),
                ),
            ],
          ),
        ),
        ListTile(
          dense: true,
          leading: const Icon(Icons.edit_outlined, size: 18),
          title: const Text('自定义…', style: TextStyle(fontSize: 13)),
          onTap: () async {
            final value = await _showCustomModelDialog(context, current);
            if (value != null && context.mounted) Navigator.of(context).pop(value);
          },
        ),
      ],
    );
  }
}
