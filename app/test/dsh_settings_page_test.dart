import 'package:fleet/client/dto_dsh.dart';
import 'package:fleet/state/dsh_state.dart';
import 'package:fleet/state/shell_nav.dart';
import 'package:fleet/ui/dsh/dsh_labels.dart';
import 'package:fleet/ui/dsh/dsh_settings_page.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

const _ready = DshState(
  engine: 'ready',
  sessions: [],
  source: 'engine',
  engineInfo: EngineInfo(version: '0.3.0-rc.4', path: '/opt/homebrew/bin/dsh', source: 'Homebrew'),
);

// PATH 上没有 dsh：服务端 engineInfo 是空对象（没有 path/version/source）
const _idleMissing = DshState(engine: 'idle', sessions: [], source: 'registry', engineInfo: EngineInfo());

class _FakeDsh extends DshStateController {
  _FakeDsh(this.data);

  final DshState data;

  @override
  Future<DshState> build() async => data;
}

class _BrokenDsh extends DshStateController {
  @override
  Future<DshState> build() async => throw Exception('引擎不可用');
}

const _models = ModelsCatalog(
  defaultRef: DshModelRef(provider: 'gateway', model: 'DeepSeek-Flash'),
  routableProviders: ['gateway'],
  groups: [
    ProviderGroup(
      id: 'gateway',
      name: '演示网关',
      models: [ModelOption(id: 'DeepSeek-Flash', name: 'DeepSeek Flash')],
    ),
  ],
);

const _permissions = DshPermissionCatalog(
  options: [DshPermissionOption(value: 'default', name: '标准')],
  defaultPreset: 'default',
);

// 同一测试里多次 pumpWidget：不带 key 会复用旧容器
Widget _host(DshStateController dsh, {ShellPage page = ShellPage.settings}) => ProviderScope(
  key: UniqueKey(),
  overrides: [
    dshStateProvider.overrideWith(() => dsh),
    dshModelsProvider.overrideWith((ref) async => _models),
    dshPermissionsProvider.overrideWith((ref) async => _permissions),
  ],
  child: MaterialApp(
    home: Consumer(
      builder: (context, ref, _) {
        // 镜像 agents_page：新建请求一到就同步 showDialog（maybePop 的微任务在这之后才跑）
        ref.listen<NewChatRequest>(newChatRequestProvider, (previous, next) {
          if (previous?.seq == next.seq) return;
          showDialog<void>(
            context: context,
            builder: (_) => const AlertDialog(title: Text('新建对话')),
          );
        });
        return Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              // 预置 shell 页：验证「用它聊天」会切回对话页
              onPressed: () {
                ProviderScope.containerOf(context).read(shellPageProvider.notifier).select(page);
                Navigator.of(context).push(DshSettingsPage.route());
              },
              child: const Text('open'),
            ),
          ),
        );
      },
    ),
  ),
);

// 页面比默认 800×600 视口长：ListView 懒构建，下方卡片要么拉高视口要么滚到可见
void _tallViewport(WidgetTester tester) {
  tester.view.physicalSize = const Size(1000, 2000);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);
}

void main() {
  test('dshEngineLabel 映射引擎状态，未知值原样透传', () {
    expect(dshEngineLabel('ready'), '可用');
    expect(dshEngineLabel('starting'), '启动中');
    expect(dshEngineLabel('idle'), '未启动');
    expect(dshEngineLabel('stopping'), '停止中');
    expect(dshEngineLabel('stopped'), '已停止');
    expect(dshEngineLabel('error'), '异常');
    expect(dshEngineLabel(null), '未连接');
    expect(dshEngineLabel('dsh 0.3.0'), 'dsh 0.3.0');
  });

  test('dshDefaultModelSummary 带默认路由与模型数', () {
    expect(dshDefaultModelSummary(_models), '默认模型 gateway/DeepSeek-Flash · 1 个可选模型');
    const none = ModelsCatalog(defaultRef: null, routableProviders: [], groups: []);
    expect(dshDefaultModelSummary(none), '未配置默认路由，使用引擎默认模型');
  });

  testWidgets('DSH 设置页：hero 状态/版本/来源，「用它聊天」，新对话默认值只读行，版本卡，CLI 与路径', (tester) async {
    _tallViewport(tester);
    await tester.pumpWidget(_host(_FakeDsh(_ready)));
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    expect(find.byType(DshSettingsPage), findsOneWidget);
    expect(find.text('DSH'), findsOneWidget);
    expect(find.text('可用 · 0.3.0-rc.4 · Homebrew'), findsOneWidget);
    expect(find.text('新对话默认值'), findsOneWidget);
    expect(find.text('模型和思考深度'), findsOneWidget);
    expect(find.text('默认模型 gateway/DeepSeek-Flash · 1 个可选模型'), findsOneWidget);
    expect(find.text('权限模式'), findsOneWidget);
    expect(find.text('引擎默认（标准）；进入对话后可在权限胶囊切换'), findsOneWidget);
    expect(find.text('版本'), findsOneWidget);
    expect(find.text('0.3.0-rc.4'), findsOneWidget);
    expect(find.text('CLI 与路径'), findsOneWidget);
    expect(find.text('/opt/homebrew/bin/dsh'), findsOneWidget);
    expect(find.text('Homebrew'), findsOneWidget);
    expect(find.text('引擎命令 dsh 按 PATH 自动检测，暂不支持自定义路径'), findsOneWidget);
    expect(find.text('自定义 CLI 路径'), findsNothing);
    expect(find.byTooltip('复制路径'), findsOneWidget);

    // 「用它聊天」：退出推入页、切回对话页、带上 DSH 预选的新建请求（监听方同步弹对话框，pop 不能被它挤掉）
    final container = ProviderScope.containerOf(tester.element(find.byType(DshSettingsPage)));
    expect(container.read(shellPageProvider), ShellPage.settings);
    await tester.tap(find.text('用它聊天'));
    await tester.pumpAndSettle();
    expect(find.byType(DshSettingsPage), findsNothing);
    expect(container.read(shellPageProvider), ShellPage.agents);
    expect(container.read(newChatRequestProvider), (seq: 1, dshAgent: true));
    expect(find.text('新建对话'), findsOneWidget);
    Navigator.of(tester.element(find.text('新建对话'))).pop();
    await tester.pumpAndSettle();
    expect(find.text('open'), findsOneWidget);

    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('返回'));
    await tester.pumpAndSettle();
    expect(find.byType(DshSettingsPage), findsNothing);
  });

  testWidgets('未安装 dsh：状态照显，程序路径行提示未检测到，无版本卡，仍可点「用它聊天」', (tester) async {
    _tallViewport(tester);
    await tester.pumpWidget(_host(_FakeDsh(_idleMissing)));
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    expect(find.text('未启动'), findsOneWidget);
    expect(find.text('未在 PATH 上检测到 dsh 命令'), findsOneWidget);
    expect(find.text('版本'), findsNothing);
    expect(find.text('Homebrew'), findsNothing);
    expect(find.byTooltip('复制路径'), findsNothing);
    final container = ProviderScope.containerOf(tester.element(find.byType(DshSettingsPage)));
    await tester.tap(find.text('用它聊天'));
    await tester.pumpAndSettle();
    expect(container.read(newChatRequestProvider), (seq: 1, dshAgent: true));
  });

  testWidgets('引擎状态请求失败：显示未连接，「用它聊天」禁用', (tester) async {
    _tallViewport(tester);
    await tester.pumpWidget(_host(_BrokenDsh()));
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    expect(find.text('未连接'), findsOneWidget);
    final button = tester.widget<FilledButton>(find.widgetWithText(FilledButton, '用它聊天'));
    expect(button.onPressed, isNull);
  });

  testWidgets('引擎上次启动失败：hero 显示异常并给出提示', (tester) async {
    _tallViewport(tester);
    const errored = DshState(engine: 'error', sessions: [], source: 'registry');
    await tester.pumpWidget(_host(_FakeDsh(errored)));
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    expect(find.text('异常'), findsOneWidget);
    expect(find.textContaining('引擎上次启动失败'), findsOneWidget);
    expect(find.byType(DshSettingsPage), findsOneWidget);
  });
}
