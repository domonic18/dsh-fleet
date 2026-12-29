import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../client/api.dart';
import '../../client/dto_mcp.dart';
import '../../state/mcp_state.dart';
import '../common/fleet_dialog.dart';
import '../common/notices.dart';
import '../common/page_frame.dart';
import '../common/segmented_pill.dart';
import '../common/settings_kit.dart';

final _namePattern = RegExp(r'^[A-Za-z0-9_-]{1,32}$');
final _urlPattern = RegExp(r'^https?://\S+$', caseSensitive: false);

List<String> _lines(String text) => [
  for (final line in text.split('\n'))
    if (line.trim().isNotEmpty) line.trim(),
];

Map<String, String> _parsePairs(String text, String separator, {required bool trimValue}) {
  final out = <String, String>{};
  for (final line in _lines(text)) {
    final index = line.indexOf(separator);
    final value = line.substring(index + separator.length);
    out[line.substring(0, index).trim()] = trimValue ? value.trim() : value;
  }
  return out;
}

String _pairsText(Map<String, String> entries, String separator) => [
  for (final entry in entries.entries) '${entry.key}$separator${entry.value}',
].join('\n');

/// MCP 服务器新建/编辑页：按传输方式（stdio / streamable-http）只展示该组字段，编辑时保留表单不编辑的 oauth/reconnect/超时
class McpServerFormPage extends ConsumerStatefulWidget {
  const McpServerFormPage({this.server, super.key});

  static Route<bool> route({McpServerRecord? server}) =>
      MaterialPageRoute<bool>(builder: (_) => McpServerFormPage(server: server));

  final McpServerRecord? server;

  @override
  ConsumerState<McpServerFormPage> createState() => _McpServerFormPageState();
}

class _McpServerFormPageState extends ConsumerState<McpServerFormPage> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _name;
  late final TextEditingController _command;
  late final TextEditingController _args;
  late final TextEditingController _env;
  late final TextEditingController _cwd;
  late final TextEditingController _url;
  late final TextEditingController _headers;
  late String _transport;
  late bool _enabled;
  late String _toolLoading;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    final server = widget.server;
    final entry = server?.entry;
    _name = TextEditingController(text: server?.name ?? '');
    _command = TextEditingController(text: entry?.command ?? '');
    _args = TextEditingController(text: (entry?.args ?? const []).join('\n'));
    _env = TextEditingController(text: _pairsText(entry?.env ?? const {}, '='));
    _cwd = TextEditingController(text: entry?.cwd ?? '');
    _url = TextEditingController(text: entry?.url ?? '');
    _headers = TextEditingController(text: _pairsText(entry?.headers ?? const {}, ': '));
    _transport = entry?.transport ?? 'stdio';
    _enabled = entry?.enabled ?? true;
    _toolLoading = entry?.toolLoading ?? 'eager';
  }

  @override
  void dispose() {
    for (final controller in [_name, _command, _args, _env, _cwd, _url, _headers]) {
      controller.dispose();
    }
    super.dispose();
  }

  String? _validateName(String? value) {
    final name = (value ?? '').trim();
    if (!_namePattern.hasMatch(name)) return '1–32 位字母、数字、下划线或连字符';
    if (widget.server == null) {
      final exists = ref.read(mcpConfigProvider).value?.servers.any((server) => server.name == name) ?? false;
      if (exists) return '名称已存在';
    }
    return null;
  }

  String? _validateCommand(String? value) => (value ?? '').trim().isEmpty ? '启动命令不能为空' : null;

  String? _validateUrl(String? value) {
    final url = (value ?? '').trim();
    if (url.isEmpty) return 'URL 不能为空';
    // 含 ${...} 模板（凭据/变量替换）的 URL 交给宿主校验
    if (!url.contains(r'${') && !_urlPattern.hasMatch(url)) return 'URL 须为 http:// 或 https:// 地址';
    return null;
  }

  String? _validateEnv(String? value) {
    for (final line in _lines(value ?? '')) {
      if (line.indexOf('=') <= 0) return '每行须为 KEY=VALUE';
    }
    return null;
  }

  String? _validateHeaders(String? value) {
    for (final line in _lines(value ?? '')) {
      if (line.indexOf(':') <= 0) return '每行须为 Name: value';
    }
    return null;
  }

  McpServerEntry _buildEntry() {
    final existing = widget.server?.entry;
    return McpServerEntry(
      transport: _transport,
      command: _command.text.trim(),
      args: _lines(_args.text),
      env: _parsePairs(_env.text, '=', trimValue: true),
      cwd: _cwd.text.trim(),
      url: _url.text.trim(),
      headers: _parsePairs(_headers.text, ':', trimValue: true),
      enabled: _enabled,
      toolLoading: _toolLoading,
      toolCallTimeoutMs: existing?.toolCallTimeoutMs,
      startupTimeoutMs: existing?.startupTimeoutMs,
      closeTimeoutMs: existing?.closeTimeoutMs,
      reconnect: existing?.reconnect,
      oauth: existing?.oauth,
    );
  }

  Future<void> _save() async {
    final valid = _formKey.currentState?.validate() ?? false;
    if (_saving || !valid) return;
    final name = _name.text.trim();
    setState(() => _saving = true);
    try {
      await ref.read(mcpConfigProvider.notifier).save(name, _buildEntry());
      if (!mounted) return;
      showNotice(context, '已保存「$name」');
      Navigator.of(context).pop(true);
    } on ApiException catch (error) {
      if (mounted) showNotice(context, error.message);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final editing = widget.server != null;
    final hasOauth = editing && widget.server!.entry.oauth != null;
    return Scaffold(
      body: Theme(
        data: theme.copyWith(inputDecorationTheme: fleetInputDecorationTheme(scheme)),
        child: Stack(
          children: [
            Positioned.fill(
              child: SettingsPageBody(
                title: editing ? '编辑 MCP 服务器' : '添加 MCP 服务器',
                subtitle: '保存后写入 mcp-manager 的 user 层，引擎即时重载',
                children: [
                  Form(
                    key: _formKey,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        FieldBlock(
                          label: '名称',
                          child: TextFormField(
                            controller: _name,
                            enabled: !editing,
                            decoration: const InputDecoration(hintText: 'my-server'),
                            validator: _validateName,
                          ),
                        ),
                        const SizedBox(height: 16),
                        FieldBlock(
                          label: '传输方式',
                          child: SegmentedPill<String>(
                            height: 40,
                            segments: const [PillSegment('stdio', 'stdio 本地进程'), PillSegment('streamable-http', 'Streamable HTTP')],
                            selected: _transport,
                            onChanged: (value) => setState(() => _transport = value),
                          ),
                        ),
                        const SizedBox(height: 16),
                        if (_transport == 'stdio') ...[
                          FieldBlock(
                            label: '启动命令',
                            child: TextFormField(
                              controller: _command,
                              decoration: const InputDecoration(hintText: 'npx'),
                              validator: _validateCommand,
                            ),
                          ),
                          const SizedBox(height: 16),
                          FieldBlock(
                            label: '参数（每行一个）',
                            child: TextFormField(controller: _args, maxLines: 3),
                          ),
                          const SizedBox(height: 16),
                          FieldBlock(
                            label: '环境变量（每行 KEY=VALUE）',
                            child: TextFormField(
                              controller: _env,
                              maxLines: 3,
                              decoration: const InputDecoration(hintText: 'TOKEN=...'),
                              validator: _validateEnv,
                            ),
                          ),
                          const SizedBox(height: 16),
                          FieldBlock(
                            label: '工作目录（可选）',
                            child: TextFormField(controller: _cwd, decoration: const InputDecoration(hintText: '/path/to/dir')),
                          ),
                        ] else ...[
                          FieldBlock(
                            label: 'URL',
                            child: TextFormField(
                              controller: _url,
                              decoration: const InputDecoration(hintText: 'https://example.com/mcp'),
                              validator: _validateUrl,
                            ),
                          ),
                          const SizedBox(height: 16),
                          FieldBlock(
                            label: '请求头（每行 Name: value）',
                            child: TextFormField(
                              controller: _headers,
                              maxLines: 3,
                              decoration: const InputDecoration(hintText: 'X-API-Key: ...'),
                              validator: _validateHeaders,
                            ),
                          ),
                          if (hasOauth) ...[
                            const SizedBox(height: 8),
                            Text('已配置 OAuth 授权，保存时保留原有 OAuth 设置。', style: TextStyle(fontSize: 12, color: scheme.onSurfaceVariant)),
                          ],
                        ],
                        const SizedBox(height: 16),
                        FieldBlock(
                          label: '工具加载',
                          child: SegmentedPill<String>(
                            height: 40,
                            segments: const [PillSegment('eager', '全部加载'), PillSegment('on-demand', '按需加载')],
                            selected: _toolLoading,
                            onChanged: (value) => setState(() => _toolLoading = value),
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 24),
                  SettingsGroupCard(
                    children: [
                      SettingsRow(
                        icon: Icons.power_settings_new,
                        title: '启用',
                        subtitle: '关闭后不连接该服务器，工具不可用',
                        trailing: Switch(value: _enabled, onChanged: (value) => setState(() => _enabled = value)),
                      ),
                    ],
                  ),
                  const SizedBox(height: 24),
                  FilledButton(
                    key: const ValueKey('mcp-save'),
                    onPressed: _saving ? null : _save,
                    style: FilledButton.styleFrom(
                      minimumSize: const Size.fromHeight(46),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                    ),
                    child: Text(_saving ? '保存中…' : '保存'),
                  ),
                ],
              ),
            ),
            Positioned(
              top: 12,
              left: 16,
              child: SafeArea(child: PageBackButton(onTap: () => Navigator.of(context).maybePop())),
            ),
          ],
        ),
      ),
    );
  }
}
