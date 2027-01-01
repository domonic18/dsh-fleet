import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../client/agents_api.dart';
import '../../client/dto.dart';
import '../../client/dto_native.dart';
import '../../state/app_state.dart';
import '../common/guard.dart';

typedef NativeSessionImporter = Future<ConversationRecord> Function({
  required String workspaceId,
  required String sessionId,
});

/// 会话列表底部的「Claude Code 历史」区：只列尚未被本工作区对话持有的原生会话，点击物化导入后选中
class NativeClaudeSection extends ConsumerStatefulWidget {
  const NativeClaudeSection({
    required this.workspace,
    required this.onSelectConversation,
    this.fetcher = fetchNativeClaudeSessions,
    this.importer = importNativeClaudeSession,
    super.key,
  });

  final WorkspaceRecord workspace;
  final void Function(String id) onSelectConversation;
  final Future<List<NativeClaudeSession>> Function(String workspaceId) fetcher;
  final NativeSessionImporter importer;

  @override
  ConsumerState<NativeClaudeSection> createState() =>
      _NativeClaudeSectionState();
}

class _NativeClaudeSectionState extends ConsumerState<NativeClaudeSection> {
  List<NativeClaudeSession> _items = const [];
  bool _loading = false;
  bool _expanded = true;
  String? _busyId;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    if (_loading) return;
    setState(() => _loading = true);
    try {
      final items = await widget.fetcher(widget.workspace.id);
      if (mounted) setState(() => _items = items);
    } on Object {
      // 扫描失败不打断会话列：保留已加载项，下次展开/刷新再试
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _import(NativeClaudeSession item) async {
    if (_busyId != null) return;
    setState(() => _busyId = item.sessionId);
    ConversationRecord? imported;
    final ok = await guardApi(context, () async {
      imported = await widget.importer(
        workspaceId: widget.workspace.id,
        sessionId: item.sessionId,
      );
    });
    if (ok && imported != null && mounted) {
      await _load();
      await ref.read(appStateProvider.notifier).refresh();
      if (mounted) widget.onSelectConversation(imported!.id);
    }
    if (mounted) setState(() => _busyId = null);
  }

  @override
  Widget build(BuildContext context) {
    if (widget.workspace.deviceId != null) return const SizedBox.shrink();
    if (_items.isEmpty && !_loading) return const SizedBox.shrink();
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final muted = theme.textTheme.labelSmall?.copyWith(
      fontSize: 11,
      color: scheme.onSurfaceVariant,
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(10, 8, 4, 2),
          child: Row(
            children: [
              Expanded(
                child: InkWell(
                  onTap: () => setState(() => _expanded = !_expanded),
                  borderRadius: BorderRadius.circular(4),
                  child: Row(
                    children: [
                      Icon(
                        _expanded
                            ? Icons.expand_more_rounded
                            : Icons.chevron_right_rounded,
                        size: 16,
                        color: scheme.onSurfaceVariant,
                      ),
                      const SizedBox(width: 4),
                      Expanded(
                        child: Text(
                          _items.isEmpty
                              ? 'Claude Code 历史'
                              : 'Claude Code 历史 · ${_items.length}',
                          style: theme.textTheme.labelSmall?.copyWith(
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                            color: scheme.onSurfaceVariant,
                          ),
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              IconButton(
                tooltip: '刷新历史会话',
                onPressed: _loading ? null : _load,
                icon: const Icon(Icons.refresh_rounded, size: 15),
                color: scheme.onSurfaceVariant,
                visualDensity: VisualDensity.compact,
                constraints: const BoxConstraints.tightFor(
                  width: 28,
                  height: 28,
                ),
                padding: EdgeInsets.zero,
              ),
            ],
          ),
        ),
        if (_expanded)
          for (final item in _items)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 1),
              child: InkWell(
                key: ValueKey('native-claude-${item.sessionId}'),
                borderRadius: BorderRadius.circular(6),
                onTap: _busyId == null ? () => _import(item) : null,
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 6,
                  ),
                  child: Row(
                    children: [
                      Icon(
                        Icons.history_rounded,
                        size: 15,
                        color: scheme.onSurfaceVariant,
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              item.title,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: theme.textTheme.bodySmall?.copyWith(
                                fontSize: 12,
                              ),
                            ),
                            if (item.preview.isNotEmpty)
                              Text(
                                item.preview,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: muted,
                              ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 6),
                      if (_busyId == item.sessionId)
                        const SizedBox(
                          width: 14,
                          height: 14,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      else
                        Icon(
                          Icons.download_rounded,
                          size: 14,
                          color: scheme.onSurfaceVariant,
                        ),
                    ],
                  ),
                ),
              ),
            ),
      ],
    );
  }
}
