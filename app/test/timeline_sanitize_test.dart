import 'package:flutter_test/flutter_test.dart';

import 'package:fleet/state/timeline.dart';

void main() {
  group('投影清洗', () {
    test('助手文本、工具标题 / 输入 / 输出与 diff 里的凭据打码；用户消息不动', () {
      final timeline = Timeline();
      timeline.addUserMessage('用 sk-ant-api03-abcdefghijklmnopqrstuvwxyz012345 登录');
      timeline.startItem(
        itemId: 'a1',
        kind: ItemKind.assistant,
        text: '好的，key 是 sk-ant-api03-abcdefghijklmnopqrstuvwxyz012345',
      );
      timeline.startItem(
        itemId: 't1',
        kind: ItemKind.tool,
        toolName: 'Bash',
        title: 'curl -H "Authorization: Bearer abcdefghijklmnopqrstuvwxyz012345"',
        input: '{"token":"abc12345xyz"}',
      );
      timeline.finishItem(
        't1',
        const ItemPatch(
          status: ItemStatus.done,
          output: 'ok sk-ant-api03-abcdefghijklmnopqrstuvwxyz012345',
          diff: DiffInfo(path: 'a.env', oldText: 'API_KEY=abc12345xyz', newText: 'API_KEY=zzz99999yyy'),
        ),
      );
      expect((timeline.entries[0] as UserEntry).text, '用 sk-ant-api03-abcdefghijklmnopqrstuvwxyz012345 登录');
      expect(timeline.items['a1']?.text, '好的，key 是 sk-****');
      expect(timeline.items['t1']?.title, 'curl -H "Authorization: Bearer ****"');
      expect(timeline.items['t1']?.input, '{"token":"****"}');
      expect(timeline.items['t1']?.output, 'ok sk-****');
      expect(timeline.items['t1']?.diff?.oldText, 'API_KEY=****');
      expect(timeline.items['t1']?.diff?.newText, 'API_KEY=****');
    });

    test('线格式同样清洗；output 另剥 ANSI 转义', () {
      final timeline = Timeline();
      timeline.apply({'type': 'item-start', 'itemId': 't1', 'kind': 'tool', 'output': '\u001B[32mok\u001B[0m'});
      expect(timeline.items['t1']?.output, 'ok');
      timeline.apply({'type': 'item-delta', 'itemId': 't1', 'field': 'output', 'delta': '\u001B[31mred\u001B[0m'});
      expect(timeline.items['t1']?.text, 'red');
      timeline.apply({
        'type': 'item-update',
        'itemId': 't1',
        'patch': {'output': '\u001B[1mbold\u001B[0m'},
      });
      expect(timeline.items['t1']?.output, 'bold');
    });
  });
}
