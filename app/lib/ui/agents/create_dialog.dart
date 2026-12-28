import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../client/dto.dart';
import '../../state/agent_models.dart';
import '../../state/dsh_state.dart';
import 'mode_picker.dart' show confirmDangerousMode, dangerousModes, modeLabel, modeWithNote;

// 下拉里的哨兵值：'' = 默认，_customModelTag = 展开自由输入框，其余为禁用的状态占位项
const _customModelTag = '__custom__';
const _loadingTag = '__loading__';
const _errorTag = '__error__';
const _dshAgentTag = '__dsh__';

class CreateConversationRequest {
  const CreateConversationRequest({required this.workspaceId, this.agentId, this.model, this.permissionMode, this.dshModel});

  final String workspaceId;

  // null = DeepSeek 原生会话（走 dsh 引擎，不经外部 Agent 服务）
  final String? agentId;
  final String? model;
  final String? permissionMode;
  final DshModelRef? dshModel;

  bool get nativeDsh => agentId == null;
}

Future<CreateConversationRequest?> showCreateConversationDialog(
  BuildContext context, {
  required List<WorkspaceRecord> workspaces,
  required List<CatalogItem> catalog,
  required String? initialWorkspaceId,
}) {
  return showDialog<CreateConversationRequest>(
    context: context,
    builder: (context) => _CreateDialog(workspaces: workspaces, catalog: catalog, initialWorkspaceId: initialWorkspaceId),
  );
}

class _CreateDialog extends ConsumerStatefulWidget {
  const _CreateDialog({
    required this.workspaces,
    required this.catalog,
    required this.initialWorkspaceId,
  });

  final List<WorkspaceRecord> workspaces;
  final List<CatalogItem> catalog;
  final String? initialWorkspaceId;

  @override
  ConsumerState<_CreateDialog> createState() => _CreateDialogState();
}

class _CreateDialogState extends ConsumerState<_CreateDialog> {
  late String? _workspaceId = widget.workspaces.any((item) => item.id == widget.initialWorkspaceId)
      ? widget.initialWorkspaceId
      : widget.workspaces.firstOrNull?.id;
  late String? _agentId = widget.catalog.where((item) => item.available).firstOrNull?.id;
  String _model = '';
  String _permissionMode = '';
  String _dshModel = '';
  // 拒绝高危确认后 FormField 内部仍停在刚选项，须换 key 重建回滚显示
  int _modeFieldEpoch = 0;
  final _customModelController = TextEditingController();

  @override
  void dispose() {
    _customModelController.dispose();
    super.dispose();
  }

  bool get _native => _agentId == _dshAgentTag;
  CatalogItem? get _agent => widget.catalog.where((item) => item.id == _agentId).firstOrNull;

  // 换 Agent 后模型目录与可用权限模式都变了，选择一律回落默认
  void _selectAgent(String? value) {
    setState(() {
      _agentId = value;
      _model = '';
      _dshModel = '';
      _permissionMode = '';
      _customModelController.clear();
    });
  }

  List<DropdownMenuItem<String>> _modelItems(CatalogItem agent) {
    final models = ref.watch(agentModelsProvider(agent.id));
    final theme = Theme.of(context);
    final greyStyle = theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant);
    final middle = models.when(
      loading: () => [DropdownMenuItem(enabled: false, value: _loadingTag, child: Text('目录加载中…', style: greyStyle))],
      error: (_, _) => [DropdownMenuItem(enabled: false, value: _errorTag, child: Text('目录拉取失败', style: greyStyle))],
      data: (items) => [
        for (final model in items) DropdownMenuItem(value: model.id, child: Text(model.label ?? model.id)),
      ],
    );
    return [
      DropdownMenuItem(value: '', child: Text(agent.defaultModel == null ? '默认' : '默认（${agent.defaultModel}）')),
      ...middle,
      const DropdownMenuItem(value: _customModelTag, child: Text('自定义…')),
    ];
  }

  String _defaultModeLabel(CatalogItem agent) =>
      agent.defaultPermissionMode == null ? '默认' : '默认（${agent.defaultPermissionMode}）';

  List<DropdownMenuItem<String>> _permissionModeItems(CatalogItem agent, Color error) => [
    DropdownMenuItem(value: '', child: Text(_defaultModeLabel(agent))),
    for (final mode in agent.permissionModes) DropdownMenuItem(value: mode, child: modeWithNote(mode, error)),
  ];

  String? get _requestModel {
    if (_model == _customModelTag) {
      final text = _customModelController.text.trim();
      return text.isEmpty ? null : text;
    }
    return _model == '' ? null : _model;
  }

  DshModelRef? _requestDshModel() {
    if (_dshModel.isEmpty) return null;
    final defaultRef = ref.read(dshModelsProvider).value?.defaultRef;
    final defaultKey = defaultRef == null ? '' : '${defaultRef.provider}/${defaultRef.model}';
    if (_dshModel == defaultKey) return null;
    final slash = _dshModel.indexOf('/');
    if (slash <= 0 || slash == _dshModel.length - 1) return null;
    return DshModelRef(provider: _dshModel.substring(0, slash), model: _dshModel.substring(slash + 1));
  }

  Widget _agentField() {
    final dshUnavailable = ref.watch(dshSessionsProvider).hasError;
    return DropdownButtonFormField<String>(
      initialValue: _agentId,
      decoration: const InputDecoration(labelText: 'Agent'),
      items: [
        for (final item in widget.catalog)
          DropdownMenuItem(
            value: item.id,
            enabled: item.available,
            child: Text(item.available ? item.label : '${item.label}（未检测到 CLI）'),
          ),
        DropdownMenuItem(
          value: _dshAgentTag,
          enabled: !dshUnavailable,
          child: Text(dshUnavailable ? 'DeepSeek 原生（DSH）（引擎不可用）' : 'DeepSeek 原生（DSH）'),
        ),
      ],
      onChanged: _selectAgent,
    );
  }

  Widget _dshModelField() {
    final catalogue = ref.watch(dshModelsProvider);
    final theme = Theme.of(context);
    final greyStyle = theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant);
    return catalogue.when(
      loading: () => Text('模型目录加载中…', style: greyStyle),
      error: (_, _) => Text('模型目录不可用，将使用引擎默认模型', style: greyStyle),
      data: (catalog) {
        final defaultRef = catalog.defaultRef;
        final defaultKey = defaultRef == null ? '' : '${defaultRef.provider}/${defaultRef.model}';
        final options = [
          for (final group in catalog.groups)
            for (final model in group.models)
              (value: '${group.id}/${model.id}', label: '${model.name}（${group.name}）'),
        ];
        if (options.isEmpty) return Text('无可用模型，将使用引擎默认模型', style: greyStyle);
        return DropdownButtonFormField<String>(
          initialValue: _dshModel.isEmpty ? defaultKey : _dshModel,
          isExpanded: true,
          decoration: const InputDecoration(labelText: '模型（可选）'),
          items: [
            DropdownMenuItem(
              value: defaultKey,
              child: Text(defaultRef == null ? '引擎默认' : '引擎默认（${defaultRef.provider}/${defaultRef.model}）', overflow: TextOverflow.ellipsis),
            ),
            for (final option in options)
              if (option.value != defaultKey)
                DropdownMenuItem(value: option.value, child: Text(option.label, overflow: TextOverflow.ellipsis)),
          ],
          onChanged: (value) => setState(() => _dshModel = value ?? ''),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    if (widget.workspaces.isEmpty) {
      return AlertDialog(
        title: const Text('新建对话'),
        content: const Text('请先添加工作区。'),
        actions: [TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('关闭'))],
      );
    }
    final native = _native;
    final agent = _agent;
    final error = Theme.of(context).colorScheme.error;
    // ACP 驱动不消费 model 与权限模式，两个下拉都隐藏；原生会话有模型无权限模式
    final showModel = native || (agent != null && agent.kind != acpKind);
    final showMode = !native && agent != null && agent.permissionModes.isNotEmpty;
    return AlertDialog(
      title: const Text('新建对话'),
      content: SizedBox(
        width: 400,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            DropdownButtonFormField<String>(
              initialValue: _workspaceId,
              decoration: const InputDecoration(labelText: '工作区'),
              items: [
                for (final workspace in widget.workspaces)
                  DropdownMenuItem(value: workspace.id, child: Text(workspace.name, overflow: TextOverflow.ellipsis)),
              ],
              onChanged: (value) => setState(() => _workspaceId = value),
            ),
            const SizedBox(height: 12),
            _agentField(),
            if (showModel) ...[
              const SizedBox(height: 12),
              if (native)
                _dshModelField()
              else
                DropdownButtonFormField<String>(
                  initialValue: _model,
                  isExpanded: true,
                  decoration: const InputDecoration(labelText: '模型（可选）'),
                  items: _modelItems(agent!),
                  onChanged: (value) => setState(() => _model = value ?? ''),
                ),
              if (!native && _model == _customModelTag) ...[
                const SizedBox(height: 8),
                TextField(
                  controller: _customModelController,
                  decoration: const InputDecoration(labelText: '模型名', isDense: true),
                ),
              ],
            ],
            if (showMode) ...[
              const SizedBox(height: 12),
              DropdownButtonFormField<String>(
                key: ValueKey(_modeFieldEpoch),
                initialValue: _permissionMode,
                isExpanded: true,
                decoration: const InputDecoration(labelText: '权限模式（可选）'),
                items: _permissionModeItems(agent, error),
                selectedItemBuilder: (context) => [
                  Text(_defaultModeLabel(agent)),
                  for (final mode in agent.permissionModes) modeLabel(mode, error),
                ],
                onChanged: (value) async {
                  if (value == null) return;
                  // 高危模式与弹层一致：选中前二次确认，拒绝则回滚选择
                  if (dangerousModes.contains(value) && value != _permissionMode) {
                    final confirmed = await confirmDangerousMode(context, value);
                    if (!mounted) return;
                    if (!confirmed) {
                      setState(() => _modeFieldEpoch++);
                      return;
                    }
                  }
                  setState(() => _permissionMode = value);
                },
              ),
            ],
          ],
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('取消')),
        FilledButton(
          onPressed: _workspaceId == null || _agentId == null
              ? null
              : () => Navigator.of(context).pop(
                  native
                      ? CreateConversationRequest(workspaceId: _workspaceId!, dshModel: _requestDshModel())
                      : CreateConversationRequest(
                          workspaceId: _workspaceId!,
                          agentId: _agentId!,
                          model: _requestModel,
                          permissionMode: _permissionMode == '' ? null : _permissionMode,
                        ),
                ),
          child: const Text('创建'),
        ),
      ],
    );
  }
}
