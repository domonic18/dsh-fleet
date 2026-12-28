import 'package:fleet/client/dto.dart';
import 'package:fleet/ui/agents/agent_icons.dart';
import 'package:fleet/ui/agents/conversation_list.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

const _conversation = ConversationRecord(
  id: 'c1',
  workspaceId: 'w1',
  agentId: 'claude-code',
  kind: 'claude-code',
  title: '修一个 bug',
  createdAt: '2026-12-28T01:00:00.000Z',
  updatedAt: '2026-12-28T02:00:00.000Z',
  status: 'idle',
);

void main() {
  test('agentBrandAsset 按 id 前缀与 kind 映射品牌 SVG，未知回落通用图标', () {
    expect(agentBrandAsset('claude-code', 'claude-code'), 'assets/brands/claude.svg');
    expect(agentBrandAsset('my-agent', 'claude-code'), 'assets/brands/claude.svg');
    expect(agentBrandAsset('codex', 'codex'), 'assets/brands/openai.svg');
    expect(agentBrandAsset('acp-gemini', 'acp'), 'assets/brands/googlegemini.svg');
    expect(agentBrandAsset('acp-opencode', 'acp'), 'assets/brands/opencode.svg');
    expect(agentBrandAsset('dsh', 'dsh'), 'assets/brands/deepseek.svg');
    expect(agentBrandAsset('DeepSeek-Flash', 'unknown'), 'assets/brands/deepseek.svg');
    expect(agentBrandAsset('mine', 'acp'), isNull);
    expect(agentFallbackIcon('mine', 'acp'), Icons.extension_outlined);
    expect(agentFallbackIcon('workbuddy', 'workbuddy'), Icons.handyman_outlined);
    expect(agentFallbackIcon('other', 'unknown'), Icons.smart_toy_outlined);
  });

  testWidgets('对话行显示 Agent 图标与工作目录，原生会话区显示短 id 与 cwd', (tester) async {
    String? selectedNative;
    await tester.pumpWidget(ProviderScope(
      child: MaterialApp(
        home: Scaffold(
          body: SizedBox(
            width: 264,
            height: 600,
            child: ConversationList(
              conversations: const [_conversation],
              selectedId: null,
              onSelect: (_) {},
              onDeleted: (_) {},
              agentLabel: (_) => 'Claude Code',
              workspacePaths: const {'w1': '/Users/me/proj'},
              home: '/Users/me',
              nativeSessions: const [SessionSummary(sessionId: 'session-abc123456789xyz', cwd: '/Users/me/native')],
              selectedNativeId: null,
              onSelectNative: (id) => selectedNative = id,
            ),
          ),
        ),
      ),
    ));
    await tester.pumpAndSettle();
    expect(find.byType(SvgPicture), findsNWidgets(2));
    expect(find.text('~/proj'), findsOneWidget);
    expect(find.text('原生会话'), findsOneWidget);
    expect(find.text('abc123456789'), findsOneWidget);
    expect(find.text('~/native'), findsOneWidget);

    await tester.tap(find.text('abc123456789'));
    expect(selectedNative, 'session-abc123456789xyz');
  });
}
