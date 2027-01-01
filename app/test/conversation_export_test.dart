import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';

import 'package:fleet/client/dto.dart';
import 'package:fleet/client/turn_usage.dart';
import 'package:fleet/state/conversation_export.dart';
import 'package:fleet/state/timeline.dart';

const _conversation = ConversationRecord(
  id: 'c1',
  workspaceId: 'w1',
  agentId: 'claude-code',
  kind: 'claude-code',
  title: '修一个 bug',
  createdAt: '2026-12-28T01:00:00.000Z',
  updatedAt: '2026-12-28T02:00:00.000Z',
  status: ConversationStatus.idle,
  model: 'opus',
  permissionMode: 'plan',
  resolvedModel: 'claude-opus-4-7',
);

// 模拟服务端落盘的转录（item-final 带完整 patch，deltas 不入库）
final _transcript = <Map<String, dynamic>>[
  {
    'seq': 1,
    'at': '2026-12-28T01:00:00.000Z',
    'event': {'type': 'user-message', 'text': '帮我看看 a.ts'},
  },
  {
    'seq': 2,
    'at': '2026-12-28T01:00:01.000Z',
    'event': {'type': 'turn-start'},
  },
  {
    'seq': 3,
    'at': '2026-12-28T01:00:02.000Z',
    'event': {'type': 'item-start', 'itemId': 'a1', 'kind': 'assistant'},
  },
  {
    'seq': 4,
    'at': '2026-12-28T01:00:05.000Z',
    'event': {
      'type': 'item-final',
      'itemId': 'a1',
      'patch': {'text': '我先读文件。'},
    },
  },
  {
    'seq': 5,
    'at': '2026-12-28T01:00:06.000Z',
    'event': {'type': 'item-start', 'itemId': 'r1', 'kind': 'reasoning', 'text': '需要先看内容\n再决定'},
  },
  {
    'seq': 6,
    'at': '2026-12-28T01:00:07.000Z',
    'event': {
      'type': 'item-start',
      'itemId': 't1',
      'kind': 'tool',
      'toolName': 'Edit',
      'title': 'a.ts',
      'input': '{"old":"a"}',
      'status': 'running',
    },
  },
  {
    'seq': 7,
    'at': '2026-12-28T01:00:08.000Z',
    'event': {
      'type': 'item-final',
      'itemId': 't1',
      'patch': {'output': 'ok', 'exitCode': 0},
    },
  },
  {
    'seq': 8,
    'at': '2026-12-28T01:00:09.000Z',
    'event': {
      'type': 'item-start',
      'itemId': 'p1',
      'kind': 'approval',
      'title': '运行 rm -rf',
      'requestId': 'req1',
      'options': [
        {'id': 'allow', 'label': '允许', 'kind': 'allow'},
        {'id': 'deny', 'label': '拒绝', 'kind': 'deny'},
      ],
    },
  },
  {
    'seq': 9,
    'at': '2026-12-28T01:00:10.000Z',
    'event': {
      'type': 'item-final',
      'itemId': 'p1',
      'patch': {
        'decision': {'optionId': 'deny', 'label': '拒绝'},
      },
    },
  },
  {
    'seq': 10,
    'at': '2026-12-28T01:00:11.000Z',
    'event': {
      'type': 'item-start',
      'itemId': 'q1',
      'kind': 'question',
      'questions': [
        {
          'id': 'q',
          'header': '范围',
          'question': '改哪些文件？',
          'options': [
            {'label': '仅 a.ts'},
          ],
        },
      ],
    },
  },
  {
    'seq': 11,
    'at': '2026-12-28T01:00:12.000Z',
    'event': {
      'type': 'item-final',
      'itemId': 'q1',
      'patch': {
        'answers': {
          'q': {
            'answers': ['仅 a.ts'],
          },
        },
      },
    },
  },
  {
    'seq': 12,
    'at': '2026-12-28T01:00:13.000Z',
    'event': {'type': 'turn-end', 'status': 'ok'},
  },
  {
    'seq': 13,
    'at': '2026-12-28T01:00:14.000Z',
    'event': {'type': 'item-start', 'itemId': 'n1', 'kind': 'notice', 'text': '进程已退出'},
  },
];

List<TimelineEntry> _entries() => projectEvents(_transcript.map((record) => record['event'])).entries;

void main() {
  test('统计：回合按 turn-start，工具/审批/提问按 item-start 类型', () {
    final stats = summarizeEvents(_transcript);
    expect(stats.turns, 1);
    expect(stats.tools, 1);
    expect(stats.approvals, 1);
    expect(stats.questions, 1);
  });

  test('Markdown：元数据用对话自身配置，时间线覆盖各类条目', () {
    final markdown = exportMarkdown(
      conversation: _conversation,
      entries: _entries(),
      agentLabel: 'Claude Code',
      workspaceName: 'demo',
    );
    expect(markdown, startsWith('# 修一个 bug\n'));
    expect(markdown, contains('- Agent：Claude Code（claude-code）'));
    expect(markdown, contains('- 机器人：demo'));
    expect(markdown, contains('- 模型：opus'));
    expect(markdown, contains('- 实际模型：claude-opus-4-7'));
    expect(markdown, contains('- 权限模式：plan'));
    expect(markdown, contains('## 用户\n\n帮我看看 a.ts'));
    expect(markdown, contains('## 助手\n\n我先读文件。'));
    expect(markdown, contains('> 推理：需要先看内容 再决定'));
    expect(markdown, contains('### 工具 · Edit：a.ts\n\n- 状态：done（exit 0）'));
    expect(markdown, contains('```json\n{"old":"a"}\n```'));
    expect(markdown, contains('```\nok\n```'));
    expect(markdown, contains('### 审批 · 运行 rm -rf'));
    expect(markdown, contains('- 选项：允许 / 拒绝'));
    expect(markdown, contains('- 决定：拒绝'));
    expect(markdown, contains('### 提问 · 范围'));
    expect(markdown, contains('- 改哪些文件？：仅 a.ts'));
    expect(markdown, contains('> 提示：进程已退出'));
  });

  test('Markdown：IM 来源的用户消息标出来自哪个通道', () {
    final markdown = exportMarkdown(
      conversation: _conversation,
      entries: [
        const UserEntry(
          '修一下',
          origin: 'im',
          originDetail: MessageOrigin(channel: 'feishu', senderId: 'ou_1', chatId: 'oc_1', messageId: 'om_1'),
        ),
        const UserEntry('web 消息', origin: 'web'),
      ],
    );
    expect(markdown, contains('## 用户 · 来自飞书\n\n修一下'));
    expect(markdown, contains('## 用户\n\nweb 消息'));
  });

  test('Markdown：turn-end.usage 输出回合统计（步数按该回合工具条目计）', () {
    final tool = TimelineItem(itemId: 't', kind: ItemKind.tool, status: ItemStatus.done)..toolName = 'Bash';
    final markdown = exportMarkdown(
      conversation: _conversation,
      entries: [
        const UserEntry('跑一下'),
        ItemEntry(tool),
        const TurnEndEntry(TurnStatus.ok, usage: TurnUsage(durationMs: 12000, inputTokens: 100, outputTokens: 20)),
        const UserEntry('再跑'),
        const TurnEndEntry(TurnStatus.cancelled),
      ],
    );
    expect(markdown, contains('> 统计：12 秒 · 1 步 · 120 tokens'));
    expect('> 统计：'.allMatches(markdown).length, 1);
  });

  test('Markdown：对话未配置时回落 Agent 默认值；围栏长于内容里的反引号串', () {
    final markdown = exportMarkdown(
      conversation: const ConversationRecord(
        id: 'c',
        workspaceId: 'w',
        agentId: 'claude-code',
        kind: 'claude-code',
        title: '',
        createdAt: '',
        updatedAt: '',
        status: ConversationStatus.idle,
      ),
      entries: [
        ItemEntry(TimelineItem(itemId: 't', kind: ItemKind.tool, status: ItemStatus.done)..input = 'x\n```\ny\n````\n'),
      ],
      defaultModel: 'sonnet',
      defaultPermissionMode: 'bypassPermissions',
    );
    expect(markdown, startsWith('# 新对话'));
    expect(markdown, contains('- 模型：sonnet'));
    expect(markdown, contains('- 权限模式：bypassPermissions'));
    expect(markdown, contains('`````json\nx\n```\ny\n````\n\n`````\n'));
  });

  test('Markdown：工具带 diff 时输出 unified 补丁块并取代原始 input', () {
    final item = TimelineItem(itemId: 't', kind: ItemKind.tool, status: ItemStatus.done)
      ..toolName = 'Edit'
      ..input = '{"old_string":"world"}'
      ..diff = const DiffInfo(path: 'hello.py', oldText: "print('world')", newText: "print('fleet')");
    final markdown = exportMarkdown(conversation: _conversation, entries: [ItemEntry(item)]);
    expect(
      markdown,
      contains('```diff\n--- a/hello.py\n+++ b/hello.py\n@@ -1,1 +1,1 @@\n-print(\'world\')\n+print(\'fleet\')\n```'),
    );
    expect(markdown, isNot(contains('old_string')));
  });

  test('JSON：原样带出 conversation 与 events，附导出时间', () {
    final decoded = jsonDecode(
      exportJson({
        'conversation': {'id': 'c1'},
        'events': _transcript,
      }),
    ) as Map<String, dynamic>;
    expect(decoded['conversation'], {'id': 'c1'});
    expect((decoded['events'] as List).length, _transcript.length);
    expect(decoded['exportedAt'], isA<String>());
  });

  test('JSON：导出前递归打码', () {
    final decoded = jsonDecode(
      exportJson({
        'conversation': {'id': 'c1'},
        'events': [
          {
            'event': {
              'type': 'item-final',
              'patch': {'output': 'sk-ant-api03-abcdefghijklmnopqrstuvwxyz012345', 'exitCode': 0},
            },
          },
        ],
      }),
    ) as Map<String, dynamic>;
    final event = ((decoded['events'] as List).first as Map)['event'] as Map;
    expect(event['patch'], {'output': 'sk-****', 'exitCode': 0});
  });

  test('文件名：替换非法字符、折叠空白、限制长度', () {
    expect(exportFileName('a/b:c*?"<>|x', 'md'), matches(RegExp(r'^a_b_c______x-\d{8}T\d{4}\.md$')));
    expect(exportFileName('  多  空  格  ', 'json'), matches(RegExp(r'^多 空 格-\d{8}T\d{4}\.json$')));
    expect(exportFileName('', 'md'), matches(RegExp(r'^conversation-\d{8}T\d{4}\.md$')));
    expect(exportFileName('x' * 100, 'md').split('-')[0].length, 60);
  });
}
