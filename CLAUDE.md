# dsh-fleet - Claude Code AI 上下文文件

## 1. 项目概览与不变量

- **愿景**: 基于 DSH（DeepSeek Harness）引擎的 Agent 综合管理工具——把 DSH 与 Claude Code / Codex / WorkBuddy / ACP 等各 Agent 收进一个可看、可控、可计量的本地 Web 工作台（DSH 与 Claude/Codex 一样都是 Agent，「原生会话」概念不存在）。详见 [docs/arch/00-总体设计.md](docs/arch/00-总体设计.md)。
- **架构（2026-12-27 立项）**: 三段——**Flutter（编译 Web）UI**（`app/`）/ **Node + TypeScript 服务**（`server/`：引擎生命周期、外部 Agent 服务、HTTP + SSE API）/ **本机 `dsh` 引擎**（钉 `0.3.0-rc.4`，不打包）。
- **关键约束**（不可违反；机制细节的单一出处在下方索引的主题页，改动行为时同步那里）：
  - **dsh-Go 是 AGPL-3.0**：只取机制与协议事实，**零代码搬运**、不用其代码与素材；本仓 MIT，从第一行保持干净。
  - **仓库是公开的**：文档与示例不写真实 IP、域名、主机名、端口与密钥；密钥只走 env，不入库、不进命令行与日志。
  - **不 fork DSH、安装包不捆绑引擎本体**：客户端安装包（如 DMG）不内嵌 DSH 引擎；运行经 spawn 本机 `dsh`（桌面端首启可自动安装钉版 `dsh` 到 fleet 独立引擎目录）起独立 profile，**独立 `DSH_HOME`（默认 `~/.dsh-fleet/dsh-home`），永不碰 `~/.dsh` 与 `desktop` profile**。
  - DSH 是 MIT、开发者预览，`DeepSeek Harness` 是注册商标：不用其名称与 logo 做产品名与图标。
  - DSH 宿主 API（`v1alpha1`）是易变面：**对 dsh web API 的直接调用只允许出现在 `server/src/dsh-client/`**，业务代码不散落调用；升级宿主是单独 PR + 冒烟。
  - 外部 Agent 子进程 `spawn(command, args, { cwd, env: process.env })` **原样继承环境/HOME**，不拼 shell、不改 env、不读不写 cc-switch 与各 Agent 自身配置。
    远端 runner 由非交互 ssh 启动，继承的 PATH 只有系统目录：启动命令在 **PATH 末尾**补 `/opt/homebrew/bin`、`/usr/local/bin`、`~/.local/bin`、`~/.volta/bin`（不覆盖已有项），否则远端 Agent CLI 探测不到。
  - 每个对话最多一个子进程，首次发消息才拉起；删除 / 配置变更 / 服务退出即杀。**已有对话记录的改动（配置 / 改名 / 置顶 / 撤销删除 / 已读 / 排队）一律经 `EventLog.enqueue` 在每对话串行链上读-改-写**；链上任务抛错时等结果的调用方拿到 reject，链本身不断。
  - **kind 表是 Agent 类型的唯一入口**（`server/src/agents/kinds.ts` `AGENT_KIND_SPECS`）：新增 Agent 类型只改这张表（加 `AgentKind` 联合成员 + 一条规格，缺项编译不过），新协议家族才需要再写一套编解码器；客户端 `dto_catalog.dart` 的 `permissionModesByKind` / `effortLevelsByKind` 是它的镜像，改档位两边同步（`client-mirror.test.ts` 直接读 Dart 源码交叉校验）。
  - **两侧镜像必须同步改**（`META_KEYS` 由 `client-mirror.test.ts` 自动比对）：时间线线格式与 META_KEYS（`server/src/agents/timeline.ts` ↔ `app/lib/state/timeline.dart`）、pending 审批/提问的 `finalize` 投影规则、回合统计与 diff 抽取的客户端投影。
  - **http/ API 层安全模型**：只绑 `127.0.0.1` + Host 校验（只认 `127.0.0.1`/`localhost`，否则 403）+ POST 强制 `application/json`（415 挡跨域 simple request）+ 不发任何 CORS 头；默认无 token（靠上述同源防线）；桌面壳模式可选开启随机 token 校验（0600 `host.json` 或启动回报下发，参考 M5 runner `x-fleet-token` 机制），桌面原生模式使用 dart:io 请求（不受浏览器 CORS 限制），开启后非健康检查请求必须带 token 且服务端仍不发 CORS 头；命令走 JSON POST，事件走 SSE（握手时序：缓冲→快照→回放→实时）。**每条 SSE 独占一条 follow 连接**：`iterator.return()` 会卡在 transport 挂起的 `next()` 后面发不出 cancel 帧，断连只能 close 整条连接让引擎释放流。`FLEET_AGENTS_CONFIG` 可选 env 指向 Agents 目录 JSON 配置文件（缺省内置目录）。JSON 请求体默认 1MB，附件上传路由放宽到 28MB；`GET /api/agents/attachment` 是唯一二进制响应（`nosniff` + `no-store`；域内 `StatusError` 子类由 `server.ts` 出口统一落状态码，路由不 catch）。
  - **IM 通道（M6）不是第二条执行路径**：飞书指令仍走 `AgentsManager.prompt/respond/cancel/subscribe`，fleet 与飞书消费同一事件流；唯一直接调 `lark-cli` 的层是 `server/src/im/feishu/`；`bypassPermissions` / `full-access` 对话禁止绑定或经 IM 发指令；App Secret 只经 lark-cli stdin 过手，不落盘不进日志。
  - `make check` 是唯一质量闸门：server typecheck + lint + test + Agent 冒烟（`make agents-smoke`）+ HTTP 冒烟（`make fleet-smoke`，零凭据）+ 桌面打包冒烟（`make desktop-smoke`，零凭据）+ 引擎冒烟（`make engine-smoke`，需本机 dsh `0.3.0-rc.4`，隔离 `DSH_HOME`）+ Flutter analyze + test + build web；CI 另有独立 `engine-smoke` job。三层验证体系见 `docs/arch/00` §6；macOS DMG 打包（`make desktop-package`）需完整 Xcode 不进 `make check`，由 `.github/workflows/desktop-macos.yml`（托管 `macos-26`）在桌面相关 PR 上打包并跑 `make desktop-install-smoke` 真安装冒烟（机制见 [07-桌面客户端](docs/arch/07-桌面客户端.md)）。
  - **远程验收不映射服务端口**：dsh web 与 fleet 服务只绑 `127.0.0.1`，宿主 Host/Origin 双校验只放行回环地址（frp 直映必 403）；换机验收走 SSH 隧道（外网经 frp 只映射 SSH 端口），M5「SSH 远程 Agent 管理」即把这条通道产品化，不做端口映射、不自建中继。
  - **测试环境与分支模型**：mini 上常驻 launchd 服务 `com.dsh-fleet.staging`（独立部署目录 `~/Workspace/dsh-fleet-staging`，固定 `PORT=8899`，KeepAlive；数据仍是真实 `~/.dsh-fleet`），**功能分支 PR 回 `develop`，合并即自动部署**（self-hosted runner `macmini-dsh-fleet` → `ci.yml` deploy-staging job，`needs` 三个检查全绿，concurrency 串行；重启会杀运行中的 agent 会话）；里程碑再 PR `develop` → `main`（不部署）。换机验收 `make tunnel`（主机别名走 `~/.ssh/config`，公开仓不写真实主机），浏览器开 `127.0.0.1:8899`。

### 机制细节索引（单一出处）

| 主题页 | 内容 |
| --- | --- |
| [docs/arch/01-外部Agent.md](docs/arch/01-外部Agent.md) | Claude 原生历史会话只读发现与方案 B 物化导入、子进程与事件链细节、kind 表规格字段、模型 / 权限模式 / 思考深度（effort）、Agent 目录与默认值、一键安装、版本探测与 CLI 路径、消息排队、续跑与删除安全、附件、工具卡标题、diff 卡、agents/ 依赖方向 |
| [docs/arch/02-DSH引擎与会话.md](docs/arch/02-DSH引擎与会话.md) | dsh web 客户端协议约束（共享 WS / `{request}` 包装 / cookie 生命周期）、DSH 引擎设置页、MCP 与技能管理、DSH 会话视图对齐外部 Agent |
| [docs/arch/03-客户端UI.md](docs/arch/03-客户端UI.md) | 机器人（工作区）与会话列表、机器人记忆、文件树 / 右键菜单 / 文件预览列、列表管理（搜索 / 筛选 / 未读 / 置顶）、输入外观与桌面通知、Markdown 安全、秘钥打码与 ANSI 剥除、主题与视觉约定、布局 / 侧栏 / 标题栏 / 详情面板、回合统计、时间线滚动与无界高度坑位、语义树焦点坑位、pending 投影规则 |
| [docs/arch/04-工程结构.md](docs/arch/04-工程结构.md) | 逐文件职责与坑位（`app/lib`、`server/src`、`scripts/` 全量注释树） |
| [docs/arch/05-远程设备.md](docs/arch/05-远程设备.md) | M5 SSH 远程设备：注册表 / SSH 隧道 / 设备通道 / 状态机与重连、runner 自动安装与访问令牌、聚合代理与文件接口归属、收官验收 |
| [docs/arch/06-IM通道.md](docs/arch/06-IM通道.md) | M6 IM 通道：通道无关引擎与 ImAdapter 契约、所有者准入与配对绑定、权限收紧、出处贯穿（origin / resolvedBy）、回合呈现与发件箱、飞书 lark-cli 适配器、/api/im 与设置界面 |
| [docs/arch/07-桌面客户端.md](docs/arch/07-桌面客户端.md) | 桌面路线 B：原生 Flutter macOS 壳 + 内置 Node 跑单文件服务端、FLEET_DESKTOP token 与 host.json 0600 原子写与父进程看门狗、DesktopServerLauncher / DesktopRoot、client 原生 HTTP/SSE/prefs/平台桥、macOS 工程、钉版精简 Node 打包与签名公证及 DMG 真安装冒烟 |

## 2. 工程结构

**⚠️ 执行任何任务前先读本文件；动某一域的机制前再读对应主题页与逐文件结构树。**

```
app/                   Flutter 客户端（Web 优先；桌面端以 lib/main_desktop.dart 原生入口复用 ui/state）
  assets/brands/       Agent 品牌 SVG（Simple Icons CC0 1.0，商标归持有者）
  lib/client/          package:web 平台能力（fetch / SSE / 剪贴板 / 文件选择 / 下载等，
                       一律 conditional import facade：x.dart → x_vm.dart / x_web.dart）
                       + 各域 DTO（纯 Dart）+ HTTP 接口层（路由字符串只出现在这里）
  lib/state/           Riverpod 3 手写 Notifier（无 codegen）+ 纯 Dart 投影与规则
                       （timeline / turn_groups / dsh_* / file_tree / session_selection 等；
                       不得 import ui/）
  lib/desktop/         桌面原生壳（仅 VM，禁入 Web 树）：server_launcher（拉起内置 node 服务端）、
                       desktop_env（Contents/Resources 路径解析）、desktop_app（DesktopRoot 启动/重试根组件）
  lib/main_desktop.dart 桌面原生入口（配 app/macos/ 脚手架；细节见 docs/arch/07）
  lib/ui/              theme/（深色 ColorScheme + AppStatusColors 扩展）、shell/（外壳：
                       标题栏 / 图标栏 / 状态栏 / 列宽计算）、agents/（工作台与右侧详情面板、
                       文件树与预览）、dsh/（DSH 会话视图与设置页）、devices/（M5 设备页 / 分组头）、settings/（设置页分区）、
                       common/（共用组件；平台 guard 不得进纯 widget 文件）
server/                Node + TypeScript 服务
  src/dsh-client/      dsh web API 客户端（唯一直接调宿主 API 的层）
  src/engine/          引擎生命周期（独立 DSH_HOME、spawn、状态机、版本与路径信息）
  src/probe/           探测共享层（进程生命周期、<command> --version），agents 与 engine 共用
  src/agents/          外部 Agent 服务（三协议驱动、事件落库、目录 / 安装 / 附件 / 文件与 git、
                       排队、记忆、版本探测）；不 import dsh-client/ 与 engine/
  src/devices/         M5 SSH 远程设备（注册表 / 隧道 / 通道 / 状态机 / runner 自动安装，见 docs/arch/05）
  src/runner/          远端 runner 专用（host.json 回报 / 空闲休眠 / 访问令牌）
  src/desktop/         桌面原生壳托管服务（host.json 0600 原子写入与按 pid 清理；FLEET_DESKTOP=1 开启 token）
  src/im/              M6 IM 通道（通道无关引擎；feishu/ 薄适配器是唯一直接调 lark-cli 的层，
                       见 docs/arch/06）；不 import dsh-client/ 与 engine/，执行仍走 AgentsManager
  src/shared/          跨层无依赖叶子（StatusError、版本与提交号、进程宽限常量）
  src/http/            对 UI 的 JSON POST + SSE API（路由表 / body / sse / agents / dsh / devices /
                       remote-proxy 聚合代理 / static；
                       server.ts 组合根统一错误出口）
scripts/               L2 冒烟（engine / agents / fleet + smoke/ 子段，进 CI）、
                       browser/（浏览器层 L3 走查，手动、永不进 CI）、L3 真机脚本、部署脚本
docs/                  现行文档（arch/00 总体设计 + 01–06 主题页）
Makefile               唯一质量闸门 make check；PORT ?= 8899；start / tunnel / deploy-staging / server-build
```

- 前作 `agent-workbench`（DSH 插件线，阶段 0–5）已冻结为维护模式；可复用资产与其宿主事实见 `docs/arch/00` §7，移植时一律改写为 TS 并补类型，不整段复制宿主耦合层（`dsh-compat.*`、存储域、`client.js` 不迁）。

## 3. 通用编码规范与 AI 指令

- 你最重要的工作是管理自己的上下文。规划变更前，务必先阅读相关文件。
- KISS、YAGNI、DRY；单文件不超过 350 行，超限即拆分（`server/`、`scripts/` 的 ESLint `max-lines` 与 `app/lib`、`app/test` 的 `make app-check` 内 `wc -l` 循环 在 `make check` 卡口强制）。
- 代码风格卡口：`server/`、`scripts/` ESLint 走类型感知规则（`no-floating-promises`、`no-misused-promises`、`await-thenable` 等）+ `agents`/`im` 禁父级相对导入 `dsh-client`/`engine`；Dart 统一 `analysis_options.yaml` `page_width: 120`，`dart format --set-exit-if-changed lib test` 在 `make app-check` 强制。
- 未经用户批准不要提交到 git。不要主动创建 *.md / README（计划里点名的文档除外）。
- 永远不要模拟、不要占位符、不要省略代码；对想法的好坏坦率诚实。
- 默认不写注释：只在 WHY 不显然时写一行（隐藏约束、易踩的坑、surprising 行为）。
- 安全：外部输入边界校验；不引入命令注入、XSS 等 OWASP 风险；服务只绑 `127.0.0.1`。
- 单元测试就近放在被测文件旁（`server/src/**/*.test.ts`、`app/test/*_test.dart`）；测试夹具统一命名 `*-fixture.ts`（子进程可执行脚本用 `*-fixture.mjs`，如 `lark-fixture.mjs`、`scripts/fixtures/claude-fixture.mjs`），同样受 350 行约束；测试内异步等待用 `server/src/testing/wait-until.ts` 的 `waitUntil` 按条件轮询（生产代码禁 import，ESLint 卡口），少用固定 `sleep` / 固定 tick 次数；测试不连数据库、不依赖网络与真实引擎。集成验证分档：L2 冒烟 `scripts/engine-smoke.ts`（隔离 `DSH_HOME`，含 http 桥接段）、`scripts/agents-smoke.ts`（fixture 假 Agent，零凭据）与 `scripts/fleet-smoke.ts`（HTTP+SSE 全回路，零凭据）均进 CI；L3 真机验收手动做、永不进 CI（需真实凭据）：`scripts/chat-smoke.ts` / `scripts/claude-smoke.ts`（会写真实 `~/.dsh-fleet`，收尾恢复）与浏览器层走查 `scripts/browser/`（见下条）。
- **浏览器层 L3 走查**（`scripts/browser/l3-{claude,dsh,workbench,small-items,devices,new-chat,remote}.ts`，2026-12-31 真机回归时沉淀；手动、永不进 CI）：真实 Chromium 驱动 Flutter web 语义树 + 服务端 API 断言（页面异常、console.error、页面发出的 4xx/5xx 一律判失败），`make app-build` 后在**隔离实例**上跑——`HOME=/tmp/fleet-l3/home PORT=8898 pnpm start`（HOME 下放 `~/.dsh-fleet` 的副本，不复制凭据：外部 Agent 原样继承 `CLAUDE_CONFIG_DIR` 等环境），`OUT=<截图目录> pnpm exec tsx scripts/browser/<场景>.ts`，`URL` 改实例地址；改服务端代码要重启实例，改 Dart 要重新 build。Flutter web 自动化要点（实证）：先 `page.evaluate` 点 `flt-semantics-placeholder` 才有语义树；节点文本在 `textContent` / `aria-label`，下拉与菜单项文本在 `label` 且带尾随换行（用「包含」匹配，别比全等）；**输入框的 `aria-label` 就是占位提示、仅空着时存在**（外部对话空闲「给 X 发消息…」、运行中「回合运行中，发送将排队」，DSH 把 X 换成「DSH」，两种前缀都要认）——它消失 = 框架吃到了文本；`fill()` 只改 DOM 值，页面焦点不在该框时框架不认，须先点一下（语义点按有 200ms 去抖）再填、没吃到退回逐字敲键（`lib.ts` `typeIntoField`）；框架自己改的文本（如技能指令插入）不同步到 DOM `value`，只能靠提示消失或发出去验证；**输入框里的草稿 / 已输入文本在语义树里看不到**（TextField 的文本只存在于 DOM 编辑元素），断言草稿要按坐标点一下输入框让它聚焦再读 `textareaValues`；图片待发附件是缩略图没有文件名文本，按「移除附件」钮认；弹层 / 对话框开着时底下的控件不在语义树里；页面外发起的回合（API 直接发）页面要到下次动作或已知有回合在跑时才同步，走查里先 `load` 一次；`page.evaluate` 回调里不能定义内部函数（tsx 的 keepNames 会注入浏览器里不存在的 `__name`）。右键类验证另有一条不开语义树、真实鼠标坐标的路径（见「文件右键菜单与预览列」条）。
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
