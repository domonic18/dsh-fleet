import 'package:flutter_test/flutter_test.dart';
import 'package:fleet/state/memory_entries.dart';

void main() {
  test('解析顶层列表项：跳过围栏代码块、缩进续行并入、偏移精确指向原文', () {
    const content = '# 标题\n\n- 用 pnpm\n- 偏好中文回复\n  第二行\n\n正文\n\n```md\n- 代码里的\n```\n* 星号项\n';
    final entries = parseMemoryEntries(content);
    expect(entries.map((entry) => entry.text), ['用 pnpm', '偏好中文回复\n第二行', '星号项']);
    expect(content.substring(entries[0].start, entries[0].end), '- 用 pnpm');
    expect(content.substring(entries[1].start, entries[1].end), '- 偏好中文回复\n  第二行');
    expect(content.substring(entries[2].start, entries[2].end), '* 星号项');
  });

  test('空内容、无列表内容、只有缩进列表项时没有条目', () {
    expect(parseMemoryEntries(''), isEmpty);
    expect(parseMemoryEntries('# 只有标题\n\n正文\n'), isEmpty);
    expect(parseMemoryEntries('  - 缩进的不算\n'), isEmpty);
    expect(parseMemoryEntries('```\n- 未闭合围栏里的\n'), isEmpty);
  });

  test('添加：空文件新开「## 记忆」小节，有条目则追加在最后一条后并保留其余内容', () {
    expect(addMemoryEntry('', '  用 pnpm  '), '## 记忆\n\n- 用 pnpm\n');
    expect(addMemoryEntry('# 项目\n', 'a\nb'), '# 项目\n\n## 记忆\n\n- a\n  b\n');
    expect(addMemoryEntry('# 标题\n\n- 一\n\n正文\n', '二'), '# 标题\n\n- 一\n- 二\n\n正文\n');
    expect(addMemoryEntry('- 一', '二'), '- 一\n- 二\n');
    expect(addMemoryEntry('- 一\n正文', '二'), '- 一\n- 二\n正文');
  });

  test('替换只动该条目片段；清空文本等同删除', () {
    const content = '# 标题\n\n- 一\n- 二\n  续\n\n正文\n';
    final entries = parseMemoryEntries(content);
    expect(replaceMemoryEntry(content, entries[1], '二改\n新续'), '# 标题\n\n- 一\n- 二改\n  新续\n\n正文\n');
    expect(replaceMemoryEntry(content, entries[0], '  '), '# 标题\n\n- 二\n  续\n\n正文\n');
  });

  test('删除：连同其后换行；最后一个条目删掉时「## 记忆」标题一起清理', () {
    const content = '# 项目\n\n## 记忆\n\n- 一\n- 二\n\n正文\n';
    final entries = parseMemoryEntries(content);
    expect(removeMemoryEntry(content, entries[1]), '# 项目\n\n## 记忆\n\n- 一\n\n正文\n');
    expect(removeMemoryEntry(content, entries[0]), '# 项目\n\n## 记忆\n\n- 二\n\n正文\n');
    const single = '# 项目\n\n## 记忆\n\n- 一\n';
    expect(removeMemoryEntry(single, parseMemoryEntries(single).single), '# 项目\n');
    const only = '## 记忆\n\n- 一\n';
    expect(removeMemoryEntry(only, parseMemoryEntries(only).single), '');
    const followed = '## 记忆\n\n- 一\n\n## 其他\n正文';
    expect(removeMemoryEntry(followed, parseMemoryEntries(followed).single), '## 其他\n正文');
  });
}
