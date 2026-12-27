# dsh-fleet

> 基于 DSH（DeepSeek Harness）引擎的 Agent 综合管理工具：把 DeepSeek 原生会话与 Claude Code、Codex、WorkBuddy、ACP 等外部 Agent 收进一个可看、可控、可计量的本地 Web 工作台。

## 形态

Flutter（编译 Web）UI + Node 服务 + 本机 `dsh` 引擎（不打包引擎，独立 `DSH_HOME`）。

## 现状

M0 骨架：仓库、质量闸门 `make check`（typecheck + lint + test + 引擎装载冒烟 + Flutter analyze/test，CI 对应独立 job）与 `/api/healthz`。里程碑、架构与验证体系见 [docs/arch/00-总体设计.md](docs/arch/00-总体设计.md)。

## 快速开始

需要 Node 24、pnpm 9.15.9、宿主 `dsh 0.3.0-rc.4`（`npm install -g @deepseek-ai/dsh@0.3.0-rc.4`）。

```sh
pnpm install
make check     # 质量闸门（含引擎冒烟与 Flutter 检查）
pnpm start     # 起服务，打印监听地址
```

## 文档

- [docs/arch/00-总体设计.md](docs/arch/00-总体设计.md)：定位、三段架构、里程碑与非目标

## 许可

MIT。参考项目 dsh-Go 为 AGPL-3.0：本仓只取其机制与协议事实，零代码搬运。
