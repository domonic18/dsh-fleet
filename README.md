# dsh-fleet

> 基于 DSH（DeepSeek Harness）引擎的 Agent 综合管理工具：把 DeepSeek 原生会话与 Claude Code、Codex、WorkBuddy、ACP 等外部 Agent 收进一个可看、可控、可计量的本地 Web 工作台。

## 形态

Flutter（编译 Web）UI + Node 服务 + 本机 `dsh` 引擎（不打包引擎，独立 `DSH_HOME`）。

## 现状

M1 引擎连接已交付：`server/src/engine/`（引擎 spawn/鉴权/停机，独立 `DSH_HOME`）+ `server/src/dsh-client/`（dsh web API 客户端库：RPC 信封、单条共享 WS 多路复用、会话与流式薄封装）。

M2 外部 Agent 服务已交付：`server/src/agents/`（Claude stream-json / Codex app-server / ACP 三协议驱动 + 每对话一进程的会话运行时 + per-record JSON 存储）。

M3 API 层与工作台 UI 已交付：`server/src/http/`（JSON POST 命令 + SSE 事件流，无 token——只绑 127.0.0.1 + Host 校验 + 强制 application/json）+ `app/`（Flutter Web 双页工作台：外部 Agent 对话/审批/提问卡 + DeepSeek 原生流式会话）。

真机验收两步：

```sh
npx tsx scripts/chat-smoke.ts --configure   # 起引擎并打印 token URL，浏览器打开 Settings → Models 配一次模型凭据（落 ~/.dsh-fleet/dsh-home，永不碰 ~/.dsh）
npx tsx scripts/chat-smoke.ts --text "你好"  # 终端流式打印回复，exit 0 即验收通过；--model provider/model 可指定非默认路由
```

外部 Agent 真机验收（需本机 claude CLI 已登录，数据落 `~/.dsh-fleet/data/agents`）：

```sh
npx tsx scripts/claude-smoke.ts   # 真实 claude 两回合全链路（进程复用），终端流式打印回复，exit 0 即验收通过
```

里程碑、架构与验证体系见 [docs/arch/00-总体设计.md](docs/arch/00-总体设计.md)。

## 快速开始

需要 Node 24、pnpm 9.15.9、宿主 `dsh 0.3.0-rc.4`（`npm install -g @deepseek-ai/dsh@0.3.0-rc.4`）、Flutter SDK。

```sh
pnpm install
make check       # 质量闸门（Agent/HTTP/引擎冒烟 + Flutter analyze/test/build）
make app-build   # 构建 Flutter Web 产物到 app/build/web
pnpm start       # 起服务（自动预热引擎），打印监听地址
```

浏览器打开打印的地址即可使用工作台：外部 Agent 页完成带审批的对话，原生会话页流式对话 DeepSeek。

## 文档

- [docs/arch/00-总体设计.md](docs/arch/00-总体设计.md)：定位、三段架构、里程碑与非目标

## 许可

MIT。参考项目 dsh-Go 为 AGPL-3.0：本仓只取其机制与协议事实，零代码搬运。
