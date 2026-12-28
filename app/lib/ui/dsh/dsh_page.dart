import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../client/dto.dart';
import '../../state/dsh_state.dart';
import '../common/guard.dart';
import '../common/widgets.dart';
import '../shell/sidebar_frame.dart';
import 'session_view.dart';

class DshPage extends ConsumerStatefulWidget {
  const DshPage({super.key});

  @override
  ConsumerState<DshPage> createState() => _DshPageState();
}

class _DshPageState extends ConsumerState<DshPage> {
  String? _sessionId;

  Future<void> _createSession() async {
    final request = await showDialog<CreateDshRequest>(
      context: context,
      builder: (context) => const _CreateDshDialog(),
    );
    if (request == null) return;
    if (!mounted) return;
    await guardApi(context, () async {
      final session = await ref.read(dshSessionsProvider.notifier).createSession(cwd: request.cwd);
      final model = request.model;
      if (model != null) {
        await ref.read(dshSessionsProvider.notifier).selectModel(session.sessionId, model);
      }
      if (!mounted) return;
      setState(() => _sessionId = session.sessionId);
    });
  }

  @override
  Widget build(BuildContext context) {
    return ref.watch(dshSessionsProvider).when(
      loading: () => const Center(child: CircularProgressIndicator()),
      error: (error, _) => EmptyView('DeepSeek 引擎不可用：$error', icon: Icons.cloud_off),
      data: _buildPage,
    );
  }

  Widget _buildPage(DshState dshState) {
    final sessionId = dshState.sessions.any((item) => item.sessionId == _sessionId) ? _sessionId : null;
    return Row(
      children: [
        _Sidebar(
          dshState: dshState,
          sessionId: sessionId,
          onSelect: (id) => setState(() => _sessionId = id),
          onCreate: _createSession,
        ),
        const VerticalDivider(width: 1),
        Expanded(
          child: sessionId == null
              ? const EmptyView('新建或选择一个会话', icon: Icons.psychology_outlined)
              : DshSessionView(key: ValueKey(sessionId), sessionId: sessionId),
        ),
      ],
    );
  }
}

class _Sidebar extends StatelessWidget {
  const _Sidebar({required this.dshState, required this.sessionId, required this.onSelect, required this.onCreate});

  final DshState dshState;
  final String? sessionId;
  final void Function(String id) onSelect;
  final VoidCallback onCreate;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final muted = theme.textTheme.labelSmall?.copyWith(color: scheme.onSurfaceVariant);
    return WorkbenchSidebar(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 10, 12, 4),
            child: Row(
              children: [
                Expanded(child: Text('最近', style: theme.textTheme.bodySmall?.copyWith(fontSize: 12.5, fontWeight: FontWeight.w600, color: scheme.onSurface))),
                StatusChip(dshState.engine),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(10, 2, 10, 4),
            child: Material(
              color: scheme.surface.withValues(alpha: 0),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8), side: BorderSide(color: scheme.outlineVariant)),
              child: InkWell(
                borderRadius: BorderRadius.circular(8),
                onTap: onCreate,
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                  child: Row(
                    children: [
                      Icon(Icons.add, size: 16, color: scheme.onSurfaceVariant),
                      const SizedBox(width: 8),
                      Text('新建会话', style: theme.textTheme.bodyMedium?.copyWith(fontSize: 13)),
                    ],
                  ),
                ),
              ),
            ),
          ),
          Expanded(
            child: ListView(
              padding: const EdgeInsets.fromLTRB(8, 4, 8, 8),
              children: [
                for (final session in dshState.sessions)
                  ListTile(
                    dense: true,
                    contentPadding: const EdgeInsets.symmetric(horizontal: 10),
                    selected: session.sessionId == sessionId,
                    leading: const Icon(Icons.chat_bubble_outline, size: 18),
                    title: Text(_shortSessionId(session.sessionId), style: theme.textTheme.bodyMedium?.copyWith(fontSize: 13, fontFamily: 'monospace')),
                    subtitle: session.cwd == null ? null : Text(session.cwd!, style: muted, overflow: TextOverflow.ellipsis),
                    onTap: () => onSelect(session.sessionId),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

String _shortSessionId(String id) {
  final trimmed = id.startsWith('session-') ? id.substring(8) : id;
  return trimmed.length > 12 ? trimmed.substring(0, 12) : trimmed;
}

class CreateDshRequest {
  const CreateDshRequest({this.cwd, this.model});

  final String? cwd;
  final DshModelRef? model;
}

class _CreateDshDialog extends ConsumerStatefulWidget {
  const _CreateDshDialog();

  @override
  ConsumerState<_CreateDshDialog> createState() => _CreateDshDialogState();
}

class _CreateDshDialogState extends ConsumerState<_CreateDshDialog> {
  final _cwdController = TextEditingController();
  String? _modelValue;

  @override
  void dispose() {
    _cwdController.dispose();
    super.dispose();
  }

  void _submit() {
    final catalog = ref.read(dshModelsProvider).value;
    final defaultRef = catalog?.defaultRef;
    final defaultKey = defaultRef == null ? null : '${defaultRef.provider}/${defaultRef.model}';
    DshModelRef? model;
    final value = _modelValue;
    if (value != null && value != defaultKey) {
      final slash = value.indexOf('/');
      model = DshModelRef(provider: value.substring(0, slash), model: value.substring(slash + 1));
    }
    final cwd = _cwdController.text.trim();
    Navigator.of(context).pop(CreateDshRequest(cwd: cwd.isEmpty ? null : cwd, model: model));
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('新建原生会话'),
      content: SizedBox(
        width: 400,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            TextField(
              controller: _cwdController,
              decoration: const InputDecoration(labelText: '工作目录（可选，留空用引擎默认）'),
            ),
            const SizedBox(height: 12),
            ref.watch(dshModelsProvider).when(
              loading: () => const SizedBox(
                height: 32,
                child: Align(alignment: Alignment.centerLeft, child: CircularProgressIndicator()),
              ),
              error: (error, _) => const Text('模型目录不可用，将使用引擎默认模型', style: TextStyle(fontSize: 12)),
              data: (catalog) => _modelField(catalog),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('取消')),
        FilledButton(onPressed: _submit, child: const Text('创建')),
      ],
    );
  }

  Widget _modelField(ModelsCatalog catalog) {
    final options = [
      for (final group in catalog.groups)
        for (final model in group.models)
          (value: '${group.id}/${model.id}', label: '${model.name}（${group.name}）'),
    ];
    if (options.isEmpty) {
      return const Text('无可用模型，将使用引擎默认模型', style: TextStyle(fontSize: 12));
    }
    final defaultRef = catalog.defaultRef;
    return DropdownButtonFormField<String>(
      initialValue: _modelValue ?? (defaultRef == null ? options.first.value : '${defaultRef.provider}/${defaultRef.model}'),
      decoration: const InputDecoration(labelText: '模型'),
      items: [
        for (final option in options)
          DropdownMenuItem(value: option.value, child: Text(option.label, overflow: TextOverflow.ellipsis)),
      ],
      onChanged: (value) => setState(() => _modelValue = value),
    );
  }
}
