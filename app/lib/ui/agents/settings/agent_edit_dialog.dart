import 'package:material_ui/material_ui.dart';

import '../../../client/dto.dart';
import '../../common/fleet_dialog.dart';
import 'agent_labels.dart';
import '../mode_picker.dart' show modeLabel, modeWithNote;

final _idPattern = RegExp(r'^[A-Za-z0-9_-]{1,64}$');
const _customModelTag = '__custom__';

List<String> _lines(String text) =>
    text.split('\n').map((line) => line.trim()).where((line) => line.isNotEmpty).toList();

// 返回 directory/save 载荷，null = 取消；已有条目的 id 与类型锁定（服务端不允许改类型）
Future<Map<String, dynamic>?> showAgentEditDialog(BuildContext context, {AgentEntry? existing}) {
  return showDialog<Map<String, dynamic>>(
    context: context,
    builder: (context) => _EditDialog(existing: existing),
  );
}

class _EditDialog extends StatefulWidget {
  const _EditDialog({this.existing});

  final AgentEntry? existing;

  @override
  State<_EditDialog> createState() => _EditDialogState();
}

class _EditDialogState extends State<_EditDialog> {
  final _formKey = GlobalKey<FormState>();
  late final _idController = TextEditingController(text: widget.existing?.id ?? '');
  late final _labelController = TextEditingController(text: widget.existing?.label ?? '');
  late final _commandController = TextEditingController(text: widget.existing?.command ?? '');
  late final _argsController = TextEditingController(text: widget.existing?.args.join('\n') ?? '');
  late final _modelsController = TextEditingController(text: widget.existing?.models?.join('\n') ?? '');
  final _customModelController = TextEditingController();
  late String _kind = widget.existing?.kind ?? 'claude-code';
  // 目录里没有的默认模型（手填的）以「自定义」形态回显
  late String _defaultModel = _initialDefaultModel();
  late String _defaultPermissionMode = widget.existing?.defaultPermissionMode ?? '';

  bool get _isNew => widget.existing == null;
  // 内置条目的 id 与类型同名（claude-code / Claude Code），编辑时只展示类型不重复列 id
  bool get _showId => _isNew || widget.existing!.id != widget.existing!.kind;
  List<String> get _modelIds => _lines(_modelsController.text);
  List<String> get _permissionModes => permissionModesByKind[_kind] ?? const [];

  String _initialDefaultModel() {
    final current = widget.existing?.defaultModel;
    if (current == null || current.isEmpty) return '';
    if (widget.existing?.models?.contains(current) ?? false) return current;
    _customModelController.text = current;
    return _customModelTag;
  }

  @override
  void dispose() {
    for (final controller in [
      _idController,
      _labelController,
      _commandController,
      _argsController,
      _modelsController,
      _customModelController,
    ]) {
      controller.dispose();
    }
    super.dispose();
  }

  Map<String, dynamic> _payload() {
    final payload = <String, dynamic>{
      'id': _idController.text.trim(),
      'label': _labelController.text.trim(),
      'command': _commandController.text.trim(),
      'args': _lines(_argsController.text),
    };
    if (_isNew) payload['kind'] = _kind;
    final models = _modelIds;
    if (models.isNotEmpty) payload['models'] = models;
    final model = _defaultModel == _customModelTag ? _customModelController.text.trim() : _defaultModel;
    if (model.isNotEmpty) payload['defaultModel'] = model;
    if (_defaultPermissionMode.isNotEmpty) payload['defaultPermissionMode'] = _defaultPermissionMode;
    return payload;
  }

  void _submit() {
    if (!(_formKey.currentState?.validate() ?? false)) return;
    if (_defaultModel == _customModelTag && _customModelController.text.trim().isEmpty) return;
    Navigator.of(context).pop(_payload());
  }

  @override
  Widget build(BuildContext context) {
    final error = Theme.of(context).colorScheme.error;
    final modelOptions = _modelIds;
    return FleetDialog(
      title: _isNew ? '添加 Agent' : '编辑 Agent',
      actions: [
        const DialogCancelButton(),
        DialogPrimaryButton(label: '保存', onPressed: _submit),
      ],
      child: Form(
        key: _formKey,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (_showId) ...[
                  Expanded(
                    child: FieldBlock(
                      label: 'id',
                      child: TextFormField(
                        controller: _idController,
                        enabled: _isNew,
                        decoration: const InputDecoration(hintText: 'my-agent'),
                        validator: (value) {
                          if (!_isNew) return null;
                          final text = value?.trim() ?? '';
                          if (!_idPattern.hasMatch(text)) return '1-64 位字母、数字、- 或 _';
                          return null;
                        },
                      ),
                    ),
                  ),
                  const SizedBox(width: 12),
                ],
                Expanded(
                  child: FieldBlock(
                    label: '类型',
                    child: DropdownButtonFormField<String>(
                      initialValue: _kind,
                      isExpanded: true,
                      decoration: const InputDecoration(),
                      items: [
                        for (final entry in agentKindLabels.entries)
                          DropdownMenuItem(value: entry.key, child: Text(entry.value)),
                      ],
                      onChanged: _isNew
                          ? (value) => setState(() {
                              _kind = value ?? _kind;
                              _defaultPermissionMode = '';
                            })
                          : null,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 14),
            FieldBlock(
              label: '名称',
              child: TextFormField(
                controller: _labelController,
                decoration: const InputDecoration(hintText: '显示名称'),
                validator: (value) => (value?.trim().isEmpty ?? true) ? '名称不能为空' : null,
              ),
            ),
            const SizedBox(height: 14),
            FieldBlock(
              label: '启动命令',
              child: TextFormField(
                controller: _commandController,
                decoration: const InputDecoration(hintText: 'claude', helperText: 'PATH 上的可执行文件名或绝对路径'),
                validator: (value) => (value?.trim().isEmpty ?? true) ? '启动命令不能为空' : null,
              ),
            ),
            const SizedBox(height: 14),
            FieldBlock(
              label: '启动参数（可选，每行一个）',
              child: TextFormField(
                controller: _argsController,
                minLines: 1,
                maxLines: 4,
                decoration: const InputDecoration(hintText: '--print'),
              ),
            ),
            const SizedBox(height: 14),
            FieldBlock(
              label: '模型目录（可选，每行一个）',
              child: TextFormField(
                controller: _modelsController,
                minLines: 1,
                maxLines: 4,
                decoration: const InputDecoration(hintText: 'opus\nsonnet'),
                // 目录改掉后已选的默认模型若不在目录里，回落「无」
                onChanged: (text) {
                  final current = _defaultModel;
                  if (current.isNotEmpty && current != _customModelTag && !_lines(text).contains(current)) {
                    setState(() => _defaultModel = '');
                  }
                },
              ),
            ),
            const SizedBox(height: 14),
            FieldBlock(
              label: '默认模型',
              child: DropdownButtonFormField<String>(
                key: ValueKey(_defaultModel),
                initialValue: _defaultModel,
                isExpanded: true,
                decoration: const InputDecoration(),
                items: [
                  const DropdownMenuItem(value: '', child: Text('无（用 CLI 自身默认）')),
                  for (final model in modelOptions) DropdownMenuItem(value: model, child: Text(model)),
                  const DropdownMenuItem(value: _customModelTag, child: Text('自定义…')),
                ],
                onChanged: (value) => setState(() => _defaultModel = value ?? ''),
              ),
            ),
            if (_defaultModel == _customModelTag) ...[
              const SizedBox(height: 14),
              FieldBlock(
                label: '模型名',
                child: TextFormField(
                  controller: _customModelController,
                  decoration: const InputDecoration(),
                  validator: (value) => (value?.trim().isEmpty ?? true) ? '模型名不能为空' : null,
                ),
              ),
            ],
            if (_permissionModes.isNotEmpty) ...[
              const SizedBox(height: 14),
              FieldBlock(
                label: '默认权限模式',
                child: DropdownButtonFormField<String>(
                  initialValue: _defaultPermissionMode,
                  isExpanded: true,
                  decoration: const InputDecoration(),
                  items: [
                    const DropdownMenuItem(value: '', child: Text('无（用 CLI 自身默认）')),
                    for (final mode in _permissionModes)
                      DropdownMenuItem(value: mode, child: modeWithNote(mode, error)),
                  ],
                  selectedItemBuilder: (context) => [
                    const Text('无（用 CLI 自身默认）', overflow: TextOverflow.ellipsis),
                    for (final mode in _permissionModes) modeLabel(mode, error),
                  ],
                  onChanged: (value) => setState(() => _defaultPermissionMode = value ?? ''),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
