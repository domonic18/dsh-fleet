import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../client/api.dart';
import '../../client/dto.dart';
import '../../client/dto_memory.dart';
import '../../state/bot_memory.dart';
import '../../state/memory_entries.dart';
import '../common/guard.dart';
import '../common/page_frame.dart';
import '../common/settings_kit.dart';
import 'bot_avatar.dart';
import 'memory_dialogs.dart';

/// 机器人记忆推入页：记忆 = 工作区根 AGENTS.md 的顶层列表项，DSH / Codex 新会话自动读取，
/// Claude 经 CLAUDE.md 的 `@AGENTS.md` 导入；条目增删改，也可直接编辑原文
class BotMemoryPage extends ConsumerWidget {
  const BotMemoryPage({required this.bot, super.key});

  final WorkspaceRecord bot;

  static Route<void> route(WorkspaceRecord bot) => MaterialPageRoute<void>(builder: (_) => BotMemoryPage(bot: bot));

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return Scaffold(
      body: Stack(
        children: [
          Positioned.fill(child: _Body(bot: bot, memory: ref.watch(botMemoryProvider(bot.id)))),
          Positioned(
            top: 12,
            left: 16,
            child: SafeArea(child: PageBackButton(onTap: () => Navigator.of(context).maybePop())),
          ),
        ],
      ),
    );
  }
}

class _Body extends ConsumerWidget {
  const _Body({required this.bot, required this.memory});

  final WorkspaceRecord bot;
  final AsyncValue<BotMemory> memory;

  Future<void> _save(BuildContext context, WidgetRef ref, String content) =>
      guardApi(context, () => ref.read(botMemoryProvider(bot.id).notifier).save(content));

  Future<void> _add(BuildContext context, WidgetRef ref) async {
    final current = ref.read(botMemoryProvider(bot.id)).value;
    if (current == null) return;
    final result = await showMemoryEntryDialog(context);
    if (result == null || !context.mounted) return;
    await _save(context, ref, addMemoryEntry(current.content, result.text));
  }

  Future<void> _editEntry(BuildContext context, WidgetRef ref, MemoryEntry entry) async {
    final current = ref.read(botMemoryProvider(bot.id)).value;
    if (current == null) return;
    final result = await showMemoryEntryDialog(context, initial: entry.text, editing: true);
    if (result == null || !context.mounted) return;
    final content = result.delete ? removeMemoryEntry(current.content, entry) : replaceMemoryEntry(current.content, entry, result.text);
    await _save(context, ref, content);
  }

  Future<void> _editSource(BuildContext context, WidgetRef ref, BotMemory current) async {
    final content = await showMemorySourceDialog(context, initial: current.content);
    if (content == null || content == current.content || !context.mounted) return;
    await _save(context, ref, content);
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final scheme = Theme.of(context).colorScheme;
    return Align(
      alignment: Alignment.topCenter,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: settingsContentMaxWidth),
        child: memory.when(
          loading: () => const Padding(padding: EdgeInsets.only(top: 120), child: Center(child: CircularProgressIndicator())),
          error: (error, _) => ListView(
            padding: const EdgeInsets.fromLTRB(24, 64, 24, 40),
            children: [
              PageHero(leading: HeroTile(child: BotAvatar.forBot(bot, size: 44)), title: bot.name),
              SettingsGroupCard(
                children: [
                  SettingsRow(
                    icon: Icons.error_outline,
                    title: '记忆读取失败',
                    subtitle: error is ApiException ? error.message : error.toString(),
                    subtitleColor: scheme.error,
                    value: '重试',
                    onTap: () => ref.invalidate(botMemoryProvider(bot.id)),
                  ),
                ],
              ),
            ],
          ),
          data: (current) => _content(context, ref, current),
        ),
      ),
    );
  }

  Widget _content(BuildContext context, WidgetRef ref, BotMemory current) {
    final scheme = Theme.of(context).colorScheme;
    final entries = parseMemoryEntries(current.content);
    final empty = current.content.trim().isEmpty;
    return ListView(
      padding: const EdgeInsets.fromLTRB(24, 64, 24, 40),
      children: [
        PageHero(
          leading: HeroTile(child: BotAvatar.forBot(bot, size: 44)),
          title: bot.name,
          subtitle: Text(
            '记忆 · ${entries.length} 条 · 对新会话生效',
            style: TextStyle(fontSize: 13, color: scheme.onSurfaceVariant),
          ),
        ),
        SettingsGroupTitle(
          '记忆',
          trailing: IconButton(
            tooltip: '添加记忆',
            onPressed: () => _add(context, ref),
            icon: const Icon(Icons.add_rounded, size: 18),
            padding: EdgeInsets.zero,
            constraints: const BoxConstraints.tightFor(width: 28, height: 28),
            style: IconButton.styleFrom(
              backgroundColor: scheme.surfaceContainerHigh,
              foregroundColor: scheme.onSurface,
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(9)),
            ),
          ),
        ),
        SettingsGroupCard(
          footnote: '记忆保存在工作区根目录的 AGENTS.md：DSH 与 Codex 的新会话会自动读取，每条对应文件里一个「- 」开头的顶层列表项',
          children: [
            for (final entry in entries)
              SettingsRow(
                key: ValueKey('memory-entry-${entry.start}'),
                icon: Icons.bookmark_border,
                title: entry.text,
                titleMaxLines: 3,
                onTap: () => _editEntry(context, ref, entry),
              ),
            if (entries.isEmpty)
              SettingsRow(
                icon: Icons.auto_awesome_outlined,
                title: empty ? '还没有记忆' : 'AGENTS.md 里没有顶层列表项',
                subtitle: empty ? '点右上角「+」添加第一条' : '记忆条目只认「- 」开头的顶层列表项，其余内容可在「原文」里编辑',
                onTap: empty ? () => _add(context, ref) : null,
              ),
          ],
        ),
        if (current.claudeExists && !current.claudeImportsAgents) ...[
          const SizedBox(height: 16),
          SettingsGroupCard(
            children: const [
              SettingsRow(
                icon: Icons.info_outline,
                title: 'CLAUDE.md 还没有引用 AGENTS.md',
                subtitle: 'Claude Code 只读 CLAUDE.md；在其中加一行「@AGENTS.md」，它才能读到这些记忆',
              ),
            ],
          ),
        ],
        const SizedBox(height: 28),
        const SettingsGroupTitle('原文'),
        SettingsGroupCard(
          children: [
            SettingsRow(
              icon: Icons.description_outlined,
              title: 'AGENTS.md',
              subtitle: current.exists ? current.path : '尚未创建；添加记忆或编辑原文时创建',
              onTap: () => _editSource(context, ref, current),
            ),
          ],
        ),
      ],
    );
  }
}
