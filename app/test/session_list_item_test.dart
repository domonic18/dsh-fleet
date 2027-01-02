import 'package:fleet/client/dto.dart';
import 'package:fleet/state/session_list_item.dart';
import 'package:fleet/state/session_selection.dart';
import 'package:fleet/ui/agents/list/bot_overview.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const workspace = WorkspaceRecord(
    id: 'w1',
    path: '/Users/me/proj',
    realPath: '/private/Users/me/proj',
    name: 'proj',
    addedAt: '2026-12-01T00:00:00.000Z',
  );

  ConversationRecord conv(String id, String updatedAt, {bool pinned = false, String title = 't'}) => ConversationRecord(
    id: id,
    workspaceId: 'w1',
    agentId: 'claude-code',
    kind: 'claude-code',
    title: title,
    createdAt: '2026-12-01T00:00:00.000Z',
    updatedAt: updatedAt,
    status: ConversationStatus.idle,
    pinned: pinned,
  );

  final state = AgentsState(
    workspaces: const [workspace],
    conversations: [
      conv('c-old', '2026-12-10T00:00:00.000Z'),
      conv('c-new', '2026-12-20T00:00:00.000Z'),
      conv('c-draft', '2026-12-25T00:00:00.000Z', title: ''),
      conv('c-pin', '2026-12-05T00:00:00.000Z', pinned: true, title: '置顶'),
    ],
    catalog: const [],
    home: '/Users/me',
  );
  const sessions = [
    SessionSummary(sessionId: 's-pin', cwd: '/private/Users/me/proj', title: 'DSH 置顶', pinned: true),
    SessionSummary(sessionId: 's-1', cwd: '/Users/me/proj/', title: 'DSH 普通'),
    SessionSummary(sessionId: 's-other', cwd: '/tmp/other', title: '别的目录'),
  ];

  test('统一候选投影包含本机器人的外部对话（含草稿）与归一 cwd 匹配的 DSH 会话', () {
    final items = sessionCandidatesOfWorkspace(state, sessions, 'w1');
    expect(items.map((e) => e.itemId).toList(), ['c-old', 'c-new', 'c-draft', 'c-pin', 's-pin', 's-1']);
    expect(items.whereType<DshEntry>().map((e) => e.workspaceId), everyElement('w1'));
  });

  test('显示序与列表行一致且 buildBotSummary 同源', () {
    final ordered = orderedWorkspaceEntries(workspace, state.conversations, sessions);
    expect(ordered.map((e) => e.itemId).toList(), ['c-pin', 's-pin', 'c-new', 'c-old', 's-1']);
    expect(ordered.any((e) => e.isDraft), isFalse);
    expect(
      buildBotSummary(workspace, state.conversations, dshSessions: sessions).entries.map((e) => e.itemId).toList(),
      ordered.map((e) => e.itemId).toList(),
    );
  });

  test('defaultSessionCandidate 跳过更新的空草稿，只含 DSH 时回落首个 DSH', () {
    final candidates = sessionCandidatesOfWorkspace(state, sessions, 'w1');
    expect(defaultSessionCandidate(candidates)?.itemId, 'c-new');
    final onlyDsh = candidates.whereType<DshEntry>();
    expect(defaultSessionCandidate(onlyDsh)?.itemId, 's-pin');
    expect(defaultSessionCandidate(const []), isNull);
  });

  test('resolveSelection 吃同一候选源：混合场景下 DSH 显式选中保留、失效回落非草稿对话或 DSH', () {
    expect(
      resolveSelection(state, sessions, const DshSessionSelection('w1', 's-1')),
      const DshSessionSelection('w1', 's-1'),
    );
    expect(
      resolveSelection(state, sessions, const DshSessionSelection('w1', 's-missing')),
      const ConversationSelection('w1', 'c-new'),
    );
    const onlyDshState = AgentsState(workspaces: [workspace], conversations: [], catalog: [], home: '/Users/me');
    expect(
      resolveSelection(onlyDshState, sessions, const DshSessionSelection('w1', 's-missing')),
      const DshSessionSelection('w1', 's-pin'),
    );
  });
}
