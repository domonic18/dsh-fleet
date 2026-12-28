# dsh-fleet - Claude Code AI 上下文文件

## 1. 项目概览

- **愿景**: 基于 DSH（DeepSeek Harness）引擎的 Agent 综合管理工具——把 DeepSeek 原生会话与 Claude Code / Codex / WorkBuddy / ACP 等外部 Agent 收进一个可看、可控、可计量的本地 Web 工作台。详见 [docs/arch/00-总体设计.md](docs/arch/00-总体设计.md)。
- **架构（2026-12-27 立项）**: 三段——**Flutter（编译 Web）UI**（`app/`）/ **Node + TypeScript 服务**（`server/`：引擎生命周期、外部 Agent 服务、闸门派工、HTTP + SSE API）/ **本机 `dsh` 引擎**（钉 `0.3.0-rc.4`，不打包）。
- **关键约束**:
  - **dsh-Go 是 AGPL-3.0**：只取机制与协议事实，**零代码搬运**、不用其代码与素材；本仓 MIT，从第一行保持干净。
  - **仓库是公开的**：文档与示例不写真实 IP、域名、主机名、端口与密钥；密钥只走 env，不入库、不进命令行与日志。
  - **不 fork DSH、不打包引擎**：引擎经 spawn 本机 `dsh` 起独立 profile，**独立 `DSH_HOME`（默认 `~/.dsh-fleet/dsh-home`），永不碰 `~/.dsh` 与 `desktop` profile**。
  - DSH 宿主 API（`v1alpha1`）是易变面：**对 dsh web API 的直接调用只允许出现在 `server/src/dsh-client/`**，业务代码不散落调用；升级宿主是单独 PR + 冒烟。
  - **dsh web 客户端约束**（实证 `0.3.0-rc.4`，细则见 `docs/arch/00` §6 协议事实）：同 authority 只允许一条 API socket → 客户端单条共享 WS 多路复用；v2 cookie 与 peer socket 同生命周期，WS 断开后整个客户端作废须重建；程序化调用不带 Origin、必带 `content-type: application/json`；`{request}` 包装仅 `session/*`（含流端点）需要，`models/catalog` 不包。
  - DSH 是 MIT、开发者预览，`DeepSeek Harness` 是注册商标：不用其名称与 logo 做产品名与图标。
  - 外部 Agent 子进程 `spawn(command, args, { cwd, env: process.env })` **原样继承环境/HOME**，不拼 shell、不改 env、不读不写 cc-switch 与各 Agent 自身配置。
  - 每个对话最多一个子进程，首次发消息才拉起；删除 / 配置变更 / 服务退出即杀。delta 与事件走同一条每对话串行链（`itemId` 跨回合复用，绕过链会乱序贴到旧条目）；数据落 `~/.dsh-fleet/data/agents`（per-record JSON 文件表）。
  - **模型与权限模式**（对齐 dsh-Go 机制，文案自写）：Claude 走内置静态目录（`default/opus/sonnet/haiku`，`FLEET_AGENTS_CONFIG` 可覆盖 `models`）+ UI 恒有「自定义…」兜底；Codex 经 `model-probe.ts` 动态探测（复用 app-server 握手 `codexInitializeParams()` 防漂移；TTL 缓存 10min + 单飞 + 5s 超时，**失败不缓存**并回退静态目录；响应形状无法识别视为失败，不缓存空数组）；ACP 驱动不消费 model 与权限模式，相关 UI（胶囊/下拉）一律隐藏。切换模型/权限模式 = 服务端杀进程惰性重建，自下一条消息生效，运行中 UI 禁用（服务端本就 409）。高危模式（`bypassPermissions`/`full-access`）选择前须二次确认，胶囊/列表/下拉用警示色。弹层与对话框返回值三态统一：`null`=取消、`''`=恢复默认/清除、其余=值。
  - **Agent 目录与默认值**（设置页，对齐 dsh-Go 机制）：目录合成序 内置 → `FLEET_AGENTS_CONFIG` → 用户表 `<dataDir>/agents/<id>.json`（`directory.ts`，后者胜；env 保留给 CI/冒烟）；内置/preset 条目不可删——删除覆盖 = 恢复默认；已有条目改 kind 400；id `^[A-Za-z0-9_-]{1,64}$` 兼作文件名防穿越，`ENTRY_KEYS` 严格键集。**默认模型/权限只在发消息时解析**（`manager.effectiveConversation`：`conversation.model ?? entry.defaultModel`），只传驱动不写回对话记录；`Runtime.entryKey` 是进程指纹（kind/command/args/生效 model/权限），条目改了下次发消息杀进程重建；`saveAgent/removeAgent` 调 `killAgentRuntimes` **只回收空闲对话**，运行中回合不打断。UI 胶囊显示 `conversation.model ?? agent.defaultModel ?? '默认模型'`，提交传 `null` = 用 Agent 默认。
  - **工作区与会话列表**（对齐 dsh-Go）：工作区行菜单=在此新建对话/重命名/置顶/分组/移除，服务端排序 置顶→分组（组按首成员出现序）→其余；会话列表=标题搜索+日分组（今天/昨天/本周/更早，本地日历日周一起算）+置顶。**会话置顶不 bump updatedAt**（防跳「今天」组）且运行中允许（不杀进程）。
  - **Markdown 渲染安全策略**（`ui/common/markdown_text.dart`，纯 Flutter：`gpt_markdown` + `re_highlight`，dsh-Go 机制自写）：`html: false`；`onLinkTap` 只放行 http/https/mailto（`isOpenableLink` 挡 `javascript:`/`data:`），经 `url_launcher` 外部打开；`imageBuilder` 不拉外链图片，渲染「（图片未显示）」占位——图片只走附件链路；>50000 字符回退 `SelectableText`；代码块 >20000 字符（未闭合围栏 4000，流式每 delta 重建）不高亮直接 monospace；复制按钮 1.2s 打勾复位。
  - **diff 卡**：服务端 `agents/diff.ts extractDiff(toolName, input)` 只认 Write/Edit/MultiEdit（Write=全文新增、MultiEdit 按序拼接，各截断 20000），在 `claude-blocks.ts` 非流式路径 `summarize` 之前从原始 `block.input` 抽取，随 `item-start`/`item-update` 的 `diff` 字段下发（进 META_KEYS，timeline.dart 两侧同步）；ACP 内容块 `type:'diff'` 形状可识别才透传；codex 不做。客户端 `state/diff_lines.dart` 行级 LCS（>400×400 回退整段替换），`DiffCard` 折叠态 `path +n −m`、展开红绿行、复制 unified 补丁；导出 Markdown 复用同一算法。`claude-blocks.ts handleAssistantContent` 的 tool_use 按调用 id 找流式开过的条目——真实 CLI 的全量 assistant 消息只含当前块，content 下标与流式 content_block 对不上。
  - **附件**（`agents/attachments.ts`，对齐 dsh-Go 机制：图片 base64 内联、文件暂存 + 路径引用）：上限 图片 5MB / 文件 20MB / 每条消息 10 个 / 上传体 28MB；暂存 `<dataDir>/attachments/<conversationId>/<uuid>-<安全文件名>`（不建索引，按 id 前缀扫目录定位）；**以魔数为准不信任声明 MIME**（png/jpeg/gif/webp；声明 `image/` 但字节不符 415；声明 octet-stream 但字节是图片按图片收），base64 规范往返校验；`resolve` 只读 12 字节头 → 非图片文件 `mimeType` 回落 `application/octet-stream`；转录 `user-message.attachments` 只落元数据（无 path/data），回放经 attachment 路由按 id 取；驱动侧图片进各自内容块（claude `source.base64` / acp `image`），文件只在文本追加 `Attached file: <path>` 行（`attachmentText` 共用，让 CLI 自己读）；**先解析附件再翻 running**（缺失直接报错不留假 running）；**codex v1 不做附件**（UI 隐藏按钮、`manager.prompt` 带附件拒绝）；删会话即清目录。
  - **主题与视觉约定**（仅深色，`ThemeMode.dark`，深蓝黑自定色板）：令牌在 `app/lib/ui/theme/`——`fleet_theme.dart`（手写深色 `ColorScheme` + 组件主题：Card/ListTile/NavigationRail/PopupMenu/Dialog/BottomSheet/ExpansionTile/SnackBar/Scrollbar/Tooltip）、`status_colors.dart`（`AppStatusColors` ThemeExtension：running/pending/ok/failed/muted，`AppStatusColors.of(context)` 取不到扩展时回落 `fallback`——测试裸 `MaterialApp` 不挂主题）、`markdown_theme.dart`（`GptMarkdownThemeData` 注册进 `ThemeData.extensions`，gpt_markdown 优先读扩展）。`app/lib` 内**禁硬编码 `Colors.*`**（`grep -rnE '(^|[^A-Za-z])Colors\.' app/lib` 须清零，`AppStatusColors.` 不算），一律走 `Theme.of(context).colorScheme` / `textTheme` / `AppStatusColors`；状态标识统一 `statusLabel/statusColor/StatusChip/StatusDot`，强调卡片用 `AccentCard`（左 3px 强调条），已决议卡片用 `BannerCard`。`textTheme` 角色：正文 `bodyMedium 14/1.55`、小字 `bodySmall 12.5`、标签 `labelSmall 11`、标题 w600。助手文本无气泡直接铺页面底色、用户消息深色气泡；输入区为圆角容器 + Enter 发送 / Shift+Enter 换行。**回合折叠**（`state/turn_groups.dart` `groupTurns`）：回合 = 用户消息 + 其后条目至下一个用户消息；已结束回合（非最后回合，或最后回合且会话未运行且无 pending 审批/提问）把 reasoning/tool/approval/question 收进 `TurnSummaryCard`（折叠一行「已完成 · N 次工具调用 · N 条消息」，展开按序还原），assistant/error/notice 留可见；运行中或挂 pending 的最后回合全展开。**Todo 进度卡**：tool 条目 `toolName=='TodoWrite'` 的 input 经 `state/todo_list.dart parseTodos` 解析成功渲染 `TodoCard`（进度条 + done/total + 逐项状态图标），否则回落 `ToolCard`。
  - **回合统计（turn-end.usage）**：服务端 claude `result` 帧取 `duration_ms`/`total_cost_usd`/四维 `usage`（`input_tokens`/`output_tokens`/`cache_read_input_tokens`/`cache_creation_input_tokens`），codex `turn/completed` 取 `turn.usage.{input_tokens,output_tokens}`；只认有限非负数的已知键，缺失不带键，随 `turn-end.usage` 落库回放（存储无需变更）。客户端 `client/turn_usage.dart`（`TurnUsage` 格式化：12.3k / 1.21M、12 秒 / 1 分 44 秒、脚注「时长 · N 步 · tokens」、tooltip 四维拆分 + 费用）；`state/timeline.dart` 把 `turn-end` 投影成 `TurnEndEntry`（客户端投影，非 META_KEYS 变更）；`state/turn_groups.dart` 以它为回合边界并携带 `end/usage`；脚注挂该回合最后一条助手消息右侧，摘要卡 trailing 同文案，Markdown 导出 `> 统计：` 行。
  - **右侧「对话详情」面板**：`state/detail_panel.dart`（`detailPanelProvider`：`open` + `tab`，常量 `detailTabInfo/Diff/Usage/Todo`）；`ui/agents/detail_panel.dart`（`DetailPanel` 接 Riverpod 取当前对话/Agent 目录，渲染纯 widget `DetailPanelBody`——头部「对话详情」+ 关闭按钮、agent 卡（可用性圆点 + 名称 + kind + 生效模型 `resolvedModel ?? model ?? defaultModel`）、chips `信息 / 改动 N / 用量 / 进度`；用量仅当存在 usage、进度仅当存在 TodoWrite 时出现，无对应数据时该 tab 回落信息）；`detail_panel_tabs.dart`（`DetailData` 从时间线聚合改动/最新 Todo/计数/用量合计，`InfoTab`（详情行 + `回合 N · 工具 N · 审批 N · 提问 N`）、`DiffTab`（path `+n` `−m`，点击弹窗放大 `DiffCard(initiallyExpanded: true)`）、`UsageTab`（逐回合「第 N 回合」+ 合计）、`TodoTab`（最新 `TodoCard`））；`detail_rows.dart`（`DetailRow` 亦被详情弹窗复用）。`agents_page.dart` 在 `LayoutBuilder` 宽 ≥1100 且面板 open 时右侧挂 300px `DetailPanel`（<1100 自动隐藏）；`conversation_header.dart` 提供切换按钮（tooltip「对话详情面板」，`view_sidebar`/`view_sidebar_outlined`）。
  - **会话详情与导出是纯客户端**（`state/conversation_export.dart` 纯 Dart）：数据经既有 `GET /api/agents/conversation?conversationId=` 快照，`exportMarkdown`（标题/元数据/时间线，条目文本截 4000）/`exportJson`（原始快照）；下载经 `client/download.dart`（Blob + anchor，conditional import）。
  - `server/src/agents/` 不 import `dsh-client/` 与 `engine/`（外部 Agent 与 dsh 引擎无关），依赖单向：protocol→types/attachments（`attachmentText`）/diff；driver→protocol；model-probe→protocol/args（spawn 编排同 driver 放 agents/ 层，协议帧知识只在 protocol/）；manager→event-log/conversation/driver/attachments；store-fs→store-records；config/service→directory；service 组合根。
  - **http/ API 层安全模型（无 token）**：只绑 `127.0.0.1` + Host 校验（只认 `127.0.0.1`/`localhost`，否则 403）+ POST 强制 `application/json`（415 挡跨域 simple request）+ 不发任何 CORS 头；命令走 JSON POST，事件走 SSE（握手时序：缓冲→快照→回放→实时）。**每条 SSE 独占一条 follow 连接**：`iterator.return()` 会卡在 transport 挂起的 `next()` 后面发不出 cancel 帧，断连只能 close 整条连接让引擎释放流。`FLEET_AGENTS_CONFIG` 可选 env 指向 Agents 目录 JSON 配置文件（缺省内置目录）。JSON 请求体默认 1MB，附件上传路由放宽到 28MB；`GET /api/agents/attachment` 是唯一二进制响应（`nosniff` + `no-store`，`AttachmentError.status` 由路由转 HTTP 码）。
  - `make check` 是唯一质量闸门：server typecheck + lint + test + Agent 冒烟（`make agents-smoke`）+ HTTP 冒烟（`make fleet-smoke`，零凭据）+ 引擎冒烟（`make engine-smoke`，需本机 dsh `0.3.0-rc.4`，隔离 `DSH_HOME`）+ Flutter analyze + test + build web；CI 另有独立 `engine-smoke` job。三层验证体系见 `docs/arch/00` §6。
  - **远程验收不映射服务端口**：dsh web 与 fleet 服务只绑 `127.0.0.1`，宿主 Host/Origin 双校验只放行回环地址（frp 直映必 403）；换机验收走 SSH 隧道（外网经 frp 只映射 SSH 端口），M5「SSH 远程 Agent 管理」即把这条通道产品化，不做端口映射、不自建中继。
  - **测试环境与分支模型**：mini 上常驻 launchd 服务 `com.dsh-fleet.staging`（独立部署目录 `~/Workspace/dsh-fleet-staging`，固定 `PORT=8899`，KeepAlive；数据仍是真实 `~/.dsh-fleet`），**功能分支 PR 回 `develop`，合并即自动部署**（self-hosted runner `macmini-dsh-fleet` → `ci.yml` deploy-staging job，`needs` 三个检查全绿，concurrency 串行；重启会杀运行中的 agent 会话）；里程碑再 PR `develop` → `main`（不部署）。换机验收 `make tunnel`（主机别名走 `~/.ssh/config`，公开仓不写真实主机），浏览器开 `127.0.0.1:8899`。

## 2. 工程结构

**⚠️ 执行任何任务前先读本文件。**

```
app/                   Flutter 客户端（Web 优先）
  lib/client/         package:web 封装：api（fetch 信封解包，不加 http 包——其 web 实现不支持流式）+ 手写 SSE（退避重连、收 snapshot 归零、4xx/5xx 握手不重连）+ attachment_api（上传/删除/缩略图 URL）+ download（Blob 下载）+ file_picker（<input type=file>）；平台能力一律 conditional import facade（`x.dart` → `x_vm.dart` stub 抛 UnsupportedError / `x_web.dart`），SseDecoder 单独成文件（package:web 在 VM 测试平台不可用，纯 Dart 部分必须可单测）；dto 纯 Dart；turn_usage（`TurnUsage` 回合统计 DTO + 格式化，纯 Dart）
  lib/state/          app_state（工作区/会话目录/catalog，动作成功后重拉不做乐观更新）、conversation（SSE 帧驱动时间线 + prompt 带 attachmentIds）、agent_models（agentModelsProvider：按 Agent 拉动态模型目录）、settings_state（agentDirectoryProvider：用户 Agent 表）、dsh_state（原生会话流式 text + 事件环形缓冲）、timeline（server/src/agents/conversation.ts 的 Dart 镜像：META_KEYS 含 diff、user-message.attachments，改动须两侧同步；`turn-end` 投影成 TurnEndEntry 属客户端投影）、diff_lines（行级 LCS + unified 补丁，DiffCard 与导出共用）、conversation_export（纯 Dart 导出 Markdown/JSON：工具带 diff 时输出 `diff` 围栏块取代原始 input）、turn_groups（回合分组/折叠/状态推导，见 §1 主题与视觉约定）、todo_list（TodoWrite input 解析）、detail_panel（右侧详情面板开关与 tab 状态）
  lib/ui/              theme/（fleet_theme 深色 ColorScheme + 组件主题、status_colors AppStatusColors 扩展、markdown_theme GptMarkdownThemeData 扩展）、shell（NavigationRail 三页 + IndexedStack）、agents/（工作台：conversation_list 搜索+日分组+置顶+「时间 · Agent」副标题、workspace_list 分组头+行菜单、list_groups 纯 Dart 分组逻辑、conversation_header 标题栏、composer_area 胶囊+附件+输入区、capsules+model_sheet+mode_sheet 模型/权限胶囊与底部弹层（回落 Agent 默认值）、sheet_scaffold 弹层骨架、conversation_actions 共用重命名/删除流程、create_dialog、cards+tool_cards（MarkdownText 渲染 + 消息级复制 + TodoWrite 分派 TodoCard）、todo_card、turn_summary_card、diff_card、request_cards、attachment_chips、detail_dialog 详情+导出、detail_panel+detail_panel_tabs+detail_rows 右侧对话详情面板（信息/改动/用量/进度，`DiffCard` 支持 `initiallyExpanded` 弹窗放大）、目录浏览器）、dsh/（原生会话：模型下拉/流式 Markdown 文本卡/事件折叠卡）、settings/（settings_page：Agent 列表+关于卡；agent_edit_dialog）、common/（AccentCard/StatusChip/StatusDot/JsonCard/BannerCard/SectionLabel/PromptComposer/guardApi/markdown_text/code_block/copy_button/highlight_lang——guard 依赖 package:web，不得进纯 widget 文件）
server/                Node + TypeScript 服务
  src/dsh-client/     dsh web API 客户端（唯一直接调宿主 API 的层）：envelope（RPC 信封）、mux-protocol + transport（单条共享 WS 多路复用）、connect（token→cookie）、client（call / follow / createSession / selectModel / prompt / cancel / modelsCatalog 薄封装）
  src/engine/         引擎生命周期：home（DSH_HOME 隔离 + profile 幂等初始化）、launch（spawn + token URL 捕获 + SIGTERM→SIGKILL 停机）、engine（状态机 idle→starting→ready→stopping→stopped/error）
  src/agents/         外部 Agent 服务：protocol（三协议编解码：Claude stream-json / Codex app-server / ACP；codex-helpers 供驱动与探测共用的握手参数）、manager + conversations + workspaces + driver + model-probe（codex 模型探测：注入式 spawn，TTL 缓存+单飞+超时）+ event-log（会话运行时：每对话一进程、串行链落库+广播、取消宽限、entryKey 指纹重建）、attachments（暂存 + 魔数嗅探 + 限制，自带 AttachmentMeta/PromptInput 类型）、diff（Write/Edit/MultiEdit 变更抽取）、directory（用户 Agent 表 + 校验）、store-records + store + store-fs（per-record JSON 表，严格键校验）、catalog + fs-list + config（内置目录、合成序、models 覆盖与可用性探测）、service（组合根）；不依赖 dsh-client/ 与 engine/；测试夹具 manager-fixture / protocol/acp-fixture、codex-fixture
  src/gates/          派工闸门与退避
  src/http/           对 UI 的 JSON POST + SSE API：errors（HttpError+信封）/ body（415/413/400，limitBytes 可放宽）/ sse（data 帧+心跳+断连清理）/ agents-routes + agents-events（快照-回放-实时握手；directory save/remove、attachment upload/remove/GET 二进制、state 带 dataDir）/ dsh-bridge（领养 {port,token}、死亡重建并发共享 promise、会话注册表）/ dsh-routes + dsh-events（每 SSE 一条 follow 连接）/ static（content-type 表+SPA 兜底+防路径穿越）/ server.ts 组合根（Host 校验→healthz→/api/agents→/api/dsh→静态）；src/main.ts 接线（FLEET_AGENTS_CONFIG + Engine boot 不阻塞监听 + 停机序 closeAllConnections→server.close→agents.dispose→dsh.dispose→engine.stop）
docs/                 现行文档（arch/00 等）
scripts/              engine-smoke.ts（L2 引擎冒烟：库全链路 + 鉴权栅栏 + http 桥接段，隔离 DSH_HOME，进 CI）、agents-smoke.ts（L2 Agent 冒烟：fixture 假 Agent 真实 spawn 全链路，mkdtemp 数据目录，进 CI）、fleet-smoke.ts（L2 HTTP 冒烟：Host 403/信封/SSE 帧序/审批回路 + ⑱ Agent 目录 save/remove + ⑲ 附件全链路，零凭据，进 CI）、fixtures/fake-claude.mjs（模拟 claude stream-json 帧，非文本内容块落 spawns.jsonl 供冒烟断言）、chat-smoke.ts（L3 真机验收：持久 DSH_HOME 流式收回复，--configure 引导配模型凭据）、claude-smoke.ts（L3 真机验收：真实 claude CLI 两回合，持久数据目录，手动）、deploy-staging.sh（测试环境部署唯一入口：更新 `~/Workspace/dsh-fleet-staging` 的 develop → pnpm install → make app-build → 首次生成 launchd plist 否则 kickstart 重启 `com.dsh-fleet.staging` → 等 healthz；CI 的 deploy-staging job 与手动 `make deploy-staging` 都走它）
Makefile              唯一质量闸门 make check（含 app-build：flutter build web）；`PORT ?= 8899` 固定端口：start 起服务、tunnel SSH 隧道（主机别名 `FLEET_SSH_HOST` 默认 fleet-mini 走 ~/.ssh/config，公开仓不写真实主机）、deploy-staging 调部署脚本
```

- 前作 `agent-workbench`（DSH 插件线，阶段 0–5）已冻结为维护模式；可复用资产与其宿主事实见 `docs/arch/00` §7，移植时一律改写为 TS 并补类型，不整段复制宿主耦合层（`dsh-compat.*`、存储域、`client.js` 不迁）。

## 3. 通用编码规范与 AI 指令

- 你最重要的工作是管理自己的上下文。规划变更前，务必先阅读相关文件。
- KISS、YAGNI、DRY；单文件不超过 350 行，超限即拆分。
- 未经用户批准不要提交到 git。不要主动创建 *.md / README（计划里点名的文档除外）。
- 永远不要模拟、不要占位符、不要省略代码；对想法的好坏坦率诚实。
- 默认不写注释：只在 WHY 不显然时写一行（隐藏约束、易踩的坑、surprising 行为）。
- 安全：外部输入边界校验；不引入命令注入、XSS 等 OWASP 风险；服务只绑 `127.0.0.1`。
- 单元测试就近放在被测文件旁（`server/src/**/*.test.ts`、`app/test/*_test.dart`）；测试夹具统一命名 `*-fixture.ts`（`manager-fixture`、`protocol/acp-fixture`、`protocol/codex-fixture`），同样受 350 行约束；测试不连数据库、不依赖网络与真实引擎。集成验证分档：L2 冒烟 `scripts/engine-smoke.ts`（隔离 `DSH_HOME`，含 http 桥接段）、`scripts/agents-smoke.ts`（fixture 假 Agent，零凭据）与 `scripts/fleet-smoke.ts`（HTTP+SSE 全回路，零凭据）均进 CI；L3 真机验收手动做（`scripts/chat-smoke.ts` / `scripts/claude-smoke.ts`，需真实凭据；另有浏览器验收 `make app-build && make start`（固定 8899；测试环境常驻服务已占该端口时 `PORT=8898 make start` 另起），playwright 先 `page.evaluate` JS click 点 `flt-semantics-placeholder` 开 a11y 才有快照；会写真实 `~/.dsh-fleet`，收尾恢复），永不进 CI。
- Flutter 侧（`app/`）：学 dsh-Go 的组织机制（`ui/` 按功能域分目录、`state/` 手写 Riverpod Notifier、无 codegen），代码一行不抄。`package:web`/`dart:js_interop` 只准出现在 `lib/client/`（VM 测试平台加载不了，纯逻辑必须拆纯 Dart 文件单测）；平台能力（fetch/SSE/下载/文件选择）一律 conditional import facade：`x.dart` 只写 `export 'x_vm.dart' if (dart.library.js_interop) 'x_web.dart';`，VM stub 抛 UnsupportedError。dart2js 下 extension type interop 成员不能 tear-off（`input.remove()` 要写成闭包）；`Blob.arrayBuffer()` 返回 `JSPromise<JSArrayBuffer>`，须 `.toDart` 后再 `.toDart.asUint8List()`。Riverpod 3 family 参数经 Notifier 构造函数注入；Web 多行 TextField 不触发 onSubmitted，Enter 发送 / Shift+Enter 换行用 CallbackShortcuts。

### CodeReview（每轮迭代完成后必须执行）

除静态检查与单元测试外，每轮迭代收尾前按以下三维度 Review 并优化，问题清零后方可收尾：

1. **代码规范性**：目录组织、文件/类/函数命名、无硬编码、常量按分层统一管理
2. **代码封装性**：职责单一、模块边界清晰、不泄漏内部实现、重复逻辑合理收敛
3. **代码架构合理性**：依赖方向与分层符合 docs/arch/00 约定，无越层访问、无循环依赖

Review 中发现的规范缺口回写本文件（事故驱动沉淀）。

## 4. 任务完成后协议

1. 运行 `make check`
2. 每轮迭代完成后进行 CodeReview（按 §3），问题清零后收尾
3. 行为变更同步本文件与 docs 对应章节
