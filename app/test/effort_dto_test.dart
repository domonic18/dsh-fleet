import 'package:fleet/client/dto.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('DTO：effort 存储字段与目录 efforts/defaultEffort 解析', () {
    final conversation = ConversationRecord.fromJson({
      'id': 'c1',
      'workspaceId': 'w1',
      'agentId': 'claude-code',
      'kind': 'claude-code',
      'title': 't',
      'createdAt': '2026-12-29T00:00:00.000Z',
      'updatedAt': '2026-12-29T00:00:00.000Z',
      'status': 'idle',
      'effort': 'high',
    });
    expect(conversation.effort, 'high');

    final item = CatalogItem.fromJson({
      'id': 'claude-code',
      'kind': 'claude-code',
      'label': 'Claude Code',
      'available': true,
      'permissionModes': ['default'],
      'efforts': ['low', 'high'],
      'defaultEffort': 'low',
      'defaultModel': 'sonnet',
      'version': '2.1.123',
    });
    expect(item.efforts, ['low', 'high']);
    expect(item.defaultEffort, 'low');
    expect(item.version, '2.1.123');
    expect(item.attachments, isTrue);

    final legacy = CatalogItem.fromJson({
      'id': 'x',
      'kind': 'acp',
      'label': 'X',
      'available': true,
      'permissionModes': [],
    });
    expect(legacy.efforts, isEmpty);
    expect(legacy.defaultEffort, isNull);
    expect(legacy.version, isNull);
    final noAttach = CatalogItem.fromJson({
      'id': 'c',
      'kind': 'codex',
      'label': 'Codex',
      'available': true,
      'permissionModes': [],
      'attachments': false,
    });
    expect(noAttach.attachments, isFalse);

    final entry = AgentEntry.fromJson({
      'id': 'claude-code',
      'kind': 'claude-code',
      'label': 'Claude Code',
      'command': 'claude',
      'args': [],
      'preset': true,
      'defaultEffort': 'xhigh',
    });
    expect(entry.defaultEffort, 'xhigh');
  });

  test('DTO：模型目录 reasoning.efforts/defaultEffort 与默认路由 reasoningEffort', () {
    final catalog = ModelsCatalog.fromJson({
      'default': {'provider': 'p', 'model': 'm', 'reasoningEffort': 'high'},
      'routableProviders': ['p'],
      'groups': [
        {
          'id': 'p',
          'name': 'P',
          'models': [
            {
              'id': 'm',
              'name': 'Model M',
              'reasoning': {
                'efforts': [
                  {'id': 'off', 'name': 'Off'},
                  {'id': 'high', 'name': 'High'},
                ],
                'defaultEffort': 'high',
              },
            },
            {'id': 'plain', 'name': 'Plain'},
          ],
        },
      ],
    });
    expect(catalog.defaultRef?.reasoningEffort, 'high');
    final models = catalog.groups.single.models;
    expect(models[0].efforts.map((effort) => effort.id), ['off', 'high']);
    expect(models[0].efforts.first.name, 'Off');
    expect(models[0].defaultEffort, 'high');
    expect(models[1].efforts, isEmpty);
    expect(models[1].defaultEffort, isNull);
  });

  test('effortLevelsByKind 镜像服务端 EFFORT_LEVELS；原样覆盖', () {
    expect(effortLevelsByKind['claude-code'], ['low', 'medium', 'high', 'xhigh', 'max']);
    expect(effortLevelsByKind['codex'], ['minimal', 'low', 'medium', 'high', 'xhigh']);
    expect(effortLevelsByKind['workbuddy'], isEmpty);
    expect(effortLevelsByKind['acp'], isEmpty);
  });
}
