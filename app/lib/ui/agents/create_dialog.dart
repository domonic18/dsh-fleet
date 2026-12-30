import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../client/dto.dart';
import '../../state/agent_install.dart';
import '../../state/agent_models.dart';
import '../../state/app_state.dart';
import '../../state/dsh_state.dart';
import '../common/segmented_pill.dart';
import '../dsh/dsh_labels.dart';
import 'create_dialog_dsh.dart';
import 'effort_picker.dart';
import 'install_actions.dart';
import 'mode_picker.dart' show confirmDangerousMode, dangerousModes, modeLabel, modeWithNote;
import 'model_labels.dart';

// 下拉里的哨兵值：'' = 默认，_customModelTag = 展开自由输入框，其余为禁用的状态占位项
const _customModelTag = '__custom__';
const _loadingTag = '__loading__';
const _errorTag = '__error__';
const _dshAgentTag = '__dsh__'; // 下拉项的值；提交时换成 DshTarget

/// 新建会话发给谁：外部 Agent（走 Agent 服务）或 DSH 引擎
sealed class NewSessionTarget {
  const NewSessionTarget();
}

final class AgentTarget extends NewSessionTarget {
  const AgentTarget(this.agentId);

  final String agentId;

  @override
  bool operator ==(Object other) => other is AgentTarget && other.agentId == agentId;

  @override
  int get hashCode => agentId.hashCode;
}

final class DshTarget extends NewSessionTarget {
  const DshTarget();

  @override
  bool operator ==(Object other) => other is DshTarget;

  @override
  int get hashCode => 0;
}

class CreateConversationRequest {
  const CreateConversationRequest({required this.workspaceId, required this.target, this.model, this.permissionMode, this.effort, this.dshModel});

  final String workspaceId;
  final NewSessionTarget target;
  final String? model;
  final String? permissionMode;
  final String? effort;
  final DshModelRef? dshModel;
}

Future<CreateConversationRequest?> showCreateConversationDialog(
  BuildContext context, {
  required List<WorkspaceRecord> workspaces,
  required String? initialWorkspaceId,
  bool initialDshAgent = false,
}) {
  return showDialog<CreateConversationRequest>(
    context: context,
    builder: (context) => _CreateDialog(workspaces: workspaces, initialWorkspaceId: initialWorkspaceId, initialDshAgent: initialDshAgent),
  );
}

class _CreateDialog extends ConsumerStatefulWidget {
  const _CreateDialog({required this.workspaces, required this.initialWorkspaceId, required this.initialDshAgent});

  final List<WorkspaceRecord> workspaces;
  final String? initialWorkspaceId;
  // DSH 设置页「用它聊天」预选 DSH；引擎不可用时回落首个可用 Agent
  final bool initialDshAgent;

  @override
  ConsumerState<_CreateDialog> createState() => _CreateDialogState();
}

class _CreateDialogState extends ConsumerState<_CreateDialog> {
  late String? _workspaceId = widget.workspaces.any((item) => item.id == widget.initialWorkspaceId)
      ? widget.initialWorkspaceId
      : widget.workspaces.firstOrNull?.id;
  String _model = '';
  String _permissionMode = '';
  String _effort = '';
  DshModelRef? _dshRequest;
  // 拒绝高危确认后 FormField 内部仍停在刚选项，须换 key 重建回滚显示
  int _modeFieldEpoch = 0;
  // 选中「点击安装」项不改变选中 Agent，同样换 key 让下拉回滚显示
  int _agentFieldEpoch = 0;
  final _customModelController = TextEditingController();

  // 目录直接 watch 工作台 state：一键安装完成后下拉即时可选
  List<CatalogItem> get _catalog => ref.watch(appStateProvider).value?.catalog ?? const [];
  // null = 目录还没就绪；用户的选择总是非 null
  String? _agentId;

  @override
  void dispose() {
    _customModelController.dispose();
    super.dispose();
  }

  bool get _dsh => _agentId == _dshAgentTag;
  CatalogItem? get _agent => _catalog.where((item) => item.id == _agentId).firstOrNull;

  // 换 Agent 后模型目录、可用权限模式与思考深度都变了，选择一律回落默认
  void _selectAgent(String? value) {
    setState(() {
      _agentId = value;
      _model = '';
      _dshRequest = null;
      _permissionMode = '';
      _effort = '';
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
        for (final model in items.where((model) => !isDefaultModelAlias(model.id)))
          DropdownMenuItem(value: model.id, child: Text(model.label ?? model.id)),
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

  String _agentOptionLabel(CatalogItem item, AgentInstallProgress? progress) {
    if (item.available) return item.label;
    if (!item.installable) return '${item.label}（未检测到 CLI）';
    return progress?.running == true ? '${item.label}（安装中…）' : '${item.label}（未安装，点击安装）';
  }

  // 未安装但可一键安装的 Agent 以可选项出现：选中即安装，装好后自动选上
  Widget _agentField() {
    final dshUnavailable = ref.watch(dshSessionsProvider).hasError;
    final installs = ref.watch(agentInstallsProvider);
    final catalog = _catalog;
    return DropdownButtonFormField<String>(
      key: ValueKey('agent-$_agentFieldEpoch'),
      initialValue: _agentId,
      decoration: const InputDecoration(labelText: 'Agent'),
      items: [
        for (final item in catalog)
          DropdownMenuItem(
            value: item.id,
            enabled: item.available || (item.installable && installs[item.id]?.running != true),
            child: Text(_agentOptionLabel(item, installs[item.id])),
          ),
        DropdownMenuItem(
          value: _dshAgentTag,
          enabled: !dshUnavailable,
          child: Text(dshUnavailable ? '$dshAgentLabel（引擎不可用）' : dshAgentLabel),
        ),
      ],
      onChanged: (value) {
        if (value == null) return;
        final item = catalog.where((candidate) => candidate.id == value).firstOrNull;
        if (item != null && !item.available) {
          // 不改变选中 Agent；换 key 让下拉回滚到当前选中项
          setState(() => _agentFieldEpoch++);
          unawaited(installAgentWithNotice(context, ref, item).then((ok) {
            if (ok && mounted) _selectAgent(item.id);
          }));
          return;
        }
        _selectAgent(value);
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    // 首次拿到目录时才定默认选中（state 异步，首次 build 可能仍在加载）
    if (_agentId == null) {
      final firstAvailable = _catalog.where((item) => item.available).firstOrNull?.id;
      if (!widget.initialDshAgent) {
        _agentId = firstAvailable;
      } else {
        // 引擎状态未决时先不定默认，等下一次 build；引擎不可用时回落首个可用 Agent
        //（Riverpod 3 构建失败后是带 error 的 loading 态，不能拿 isLoading 当「未决」）
        final dsh = ref.watch(dshSessionsProvider);
        if (dsh.hasValue || dsh.hasError) _agentId = dsh.hasError ? firstAvailable : _dshAgentTag;
      }
    }
    if (widget.workspaces.isEmpty) {
      return AlertDialog(
        title: const Text('新建对话'),
        content: const Text('请先创建机器人。'),
        actions: [TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('关闭'))],
      );
    }
    final dsh = _dsh;
    final agent = _agent;
    final error = Theme.of(context).colorScheme.error;
    // ACP 驱动不消费 model 与权限模式，两个下拉都隐藏；DSH 有模型无权限模式
    final showModel = dsh || (agent != null && agent.kind != acpKind);
    final showEffort = !dsh && agent != null && agent.efforts.isNotEmpty;
    final showMode = !dsh && agent != null && agent.permissionModes.isNotEmpty;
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
              decoration: const InputDecoration(labelText: '机器人'),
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
              if (dsh)
                DshModelSection(onChanged: (selection) => _dshRequest = selection)
              else
                DropdownButtonFormField<String>(
                  initialValue: _model,
                  isExpanded: true,
                  decoration: const InputDecoration(labelText: '模型（可选）'),
                  items: _modelItems(agent!),
                  onChanged: (value) => setState(() => _model = value ?? ''),
                ),
              if (!dsh && _model == _customModelTag) ...[
                const SizedBox(height: 8),
                TextField(
                  controller: _customModelController,
                  decoration: const InputDecoration(labelText: '模型名', isDense: true),
                ),
              ],
            ],
            if (showEffort) ...[
              const SizedBox(height: 12),
              Text(
                '思考深度（可选）',
                style: Theme.of(context).textTheme.labelMedium?.copyWith(color: Theme.of(context).colorScheme.onSurfaceVariant),
              ),
              const SizedBox(height: 6),
              SegmentedPill<String>(
                key: ValueKey('effort-${agent.id}'),
                height: 38,
                segments: [
                  const PillSegment('', '默认'),
                  for (final effort in agent.efforts) PillSegment(effort, effortLabel(effort)),
                ],
                selected: _effort,
                onChanged: (value) => setState(() => _effort = value),
              ),
            ],
            if (showMode) ...[
              const SizedBox(height: 12),
              DropdownButtonFormField<String>(
                key: ValueKey('mode-$_modeFieldEpoch'),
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
                  CreateConversationRequest(
                    workspaceId: _workspaceId!,
                    target: dsh ? const DshTarget() : AgentTarget(_agentId!),
                    model: dsh ? null : _requestModel,
                    permissionMode: dsh || _permissionMode == '' ? null : _permissionMode,
                    effort: dsh || _effort == '' ? null : _effort,
                    dshModel: dsh ? _dshRequest : null,
                  ),
                ),
          child: const Text('创建'),
        ),
      ],
    );
  }
}
