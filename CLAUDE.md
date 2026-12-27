# dsh-fleet - Claude Code AI 上下文文件

## 1. 项目概览

- **愿景**: 基于 DSH（DeepSeek Harness）引擎的 Agent 综合管理工具——把 DeepSeek 原生会话与 Claude Code / Codex / WorkBuddy / ACP 等外部 Agent 收进一个可看、可控、可计量的本地 Web 工作台。详见 [docs/arch/00-总体设计.md](docs/arch/00-总体设计.md)。
- **架构（2026-12-27 立项）**: 三段——**Flutter（编译 Web）UI**（`app/`）/ **Node + TypeScript 服务**（`server/`：引擎生命周期、外部 Agent 服务、闸门派工、HTTP/WS API）/ **本机 `dsh` 引擎**（钉 `0.3.0-rc.4`，不打包）。
- **关键约束**:
  - **dsh-Go 是 AGPL-3.0**：只取机制与协议事实，**零代码搬运**、不用其代码与素材；本仓 MIT，从第一行保持干净。
  - **仓库是公开的**：文档与示例不写真实 IP、域名、主机名、端口与密钥；密钥只走 env，不入库、不进命令行与日志。
  - **不 fork DSH、不打包引擎**：引擎经 spawn 本机 `dsh` 起独立 profile，**独立 `DSH_HOME`（默认 `~/.dsh-fleet/dsh-home`），永不碰 `~/.dsh` 与 `desktop` profile**。
  - DSH 宿主 API（`v1alpha1`）是易变面：**对 dsh web API 的直接调用只允许出现在 `server/src/dsh-client/`**，业务代码不散落调用；升级宿主是单独 PR + 冒烟。
  - **dsh web 客户端约束**（实证 `0.3.0-rc.4`，细则见 `docs/arch/00` §6 协议事实）：同 authority 只允许一条 API socket → 客户端单条共享 WS 多路复用；v2 cookie 与 peer socket 同生命周期，WS 断开后整个客户端作废须重建；程序化调用不带 Origin、必带 `content-type: application/json`；`{request}` 包装仅 `session/*`（含流端点）需要，`models/catalog` 不包。
  - DSH 是 MIT、开发者预览，`DeepSeek Harness` 是注册商标：不用其名称与 logo 做产品名与图标。
  - 外部 Agent 子进程 `spawn(command, args, { cwd, env: process.env })` **原样继承环境/HOME**，不拼 shell、不改 env、不读不写 cc-switch 与各 Agent 自身配置。
  - 每个对话最多一个子进程，首次发消息才拉起；删除 / 配置变更 / 服务退出即杀。delta 与事件走同一条每对话串行链（`itemId` 跨回合复用，绕过链会乱序贴到旧条目）；数据落 `~/.dsh-fleet/data/agents`（per-record JSON 文件表）。
  - `server/src/agents/` 不 import `dsh-client/` 与 `engine/`（外部 Agent 与 dsh 引擎无关），依赖单向：protocol→types；driver→protocol；manager→event-log/conversation/driver；store-fs→store-records；service 组合根。
  - `make check` 是唯一质量闸门：server typecheck + lint + test + Agent 冒烟（`make agents-smoke`，fixture 假 Agent 真实 spawn 全链路，零凭据）+ 引擎冒烟（`make engine-smoke`，需本机 dsh `0.3.0-rc.4`，隔离 `DSH_HOME`）+ Flutter analyze + test；CI 另有独立 `engine-smoke` job。三层验证体系见 `docs/arch/00` §6。
  - **远程验收不映射服务端口**：dsh web 与 fleet 服务只绑 `127.0.0.1`，宿主 Host/Origin 双校验只放行回环地址（frp 直映必 403）；换机验收走 SSH 隧道（外网经 frp 只映射 SSH 端口），产品化远程是 M5 自建中继。

## 2. 工程结构

**⚠️ 执行任何任务前先读本文件。**

```
app/                   Flutter 客户端（Web 优先；lib/ui 按域分目录、lib/state 状态层、lib/client API 客户端）
server/                Node + TypeScript 服务
  src/dsh-client/     dsh web API 客户端（唯一直接调宿主 API 的层）：envelope（RPC 信封）、mux-protocol + transport（单条共享 WS 多路复用）、connect（token→cookie）、client（call / follow / createSession / selectModel / prompt / cancel / modelsCatalog 薄封装）
  src/engine/         引擎生命周期：home（DSH_HOME 隔离 + profile 幂等初始化）、launch（spawn + token URL 捕获 + SIGTERM→SIGKILL 停机）、engine（状态机 idle→starting→ready→stopping→stopped/error）
  src/agents/         外部 Agent 服务：protocol（三协议编解码：Claude stream-json / Codex app-server / ACP）、manager + conversations + workspaces + driver + event-log（会话运行时：每对话一进程、串行链落库+广播、取消宽限）、store-records + store + store-fs（per-record JSON 表）、catalog + fs-list + config（内置目录与可用性探测）、service（组合根）；不依赖 dsh-client/ 与 engine/
  src/gates/          派工闸门与退避
  src/http/           对 UI 的 HTTP/WS API
docs/                 现行文档（arch/00 等）
scripts/              engine-smoke.ts（L2 引擎冒烟：库全链路 + 鉴权栅栏，隔离 DSH_HOME，进 CI）、agents-smoke.ts（L2 Agent 冒烟：fixture 假 Agent 真实 spawn 全链路，mkdtemp 数据目录，进 CI）、fixtures/fake-claude.mjs（模拟 claude stream-json 帧）、chat-smoke.ts（L3 真机验收：持久 DSH_HOME 流式收回复，--configure 引导配模型凭据）、claude-smoke.ts（L3 真机验收：真实 claude CLI 两回合，持久数据目录，手动）
Makefile              唯一质量闸门 make check
```

- 前作 `agent-workbench`（DSH 插件线，阶段 0–5）已冻结为维护模式；可复用资产与其宿主事实见 `docs/arch/00` §7，移植时一律改写为 TS 并补类型，不整段复制宿主耦合层（`dsh-compat.*`、存储域、`client.js` 不迁）。

## 3. 通用编码规范与 AI 指令

- 你最重要的工作是管理自己的上下文。规划变更前，务必先阅读相关文件。
- KISS、YAGNI、DRY；单文件不超过 350 行，超限即拆分。
- 未经用户批准不要提交到 git。不要主动创建 *.md / README（计划里点名的文档除外）。
- 永远不要模拟、不要占位符、不要省略代码；对想法的好坏坦率诚实。
- 默认不写注释：只在 WHY 不显然时写一行（隐藏约束、易踩的坑、surprising 行为）。
- 安全：外部输入边界校验；不引入命令注入、XSS 等 OWASP 风险；服务只绑 `127.0.0.1`。
- 单元测试就近放在被测文件旁（`server/src/**/*.test.ts`）；测试不连数据库、不依赖网络与真实引擎。集成验证分档：L2 冒烟 `scripts/engine-smoke.ts`（隔离 `DSH_HOME`）与 `scripts/agents-smoke.ts`（fixture 假 Agent，零凭据）均进 CI；L3 真机验收手动做（`scripts/chat-smoke.ts` / `scripts/claude-smoke.ts`，需真实凭据），永不进 CI。
- Flutter 侧（`app/`）：学 dsh-Go 的组织机制（`ui/` 按功能域分目录、`state/` 手写 Riverpod Notifier、无 codegen），代码一行不抄。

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
