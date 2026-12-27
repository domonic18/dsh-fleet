.DEFAULT_GOAL := help

.PHONY: help install typecheck lint test agents-smoke fleet-smoke engine-smoke app-check app-build check start

help: ## 列出所有可用目标
	@grep -E '^[a-zA-Z_-]+:.*?## ' $(MAKEFILE_LIST) | awk 'BEGIN {FS = ":.*?## "}; {printf "  \033[36m%-12s\033[0m %s\n", $$1, $$2}'

install: ## 安装依赖(pnpm install)
	pnpm install

typecheck: ## 类型检查(server)
	pnpm run typecheck

lint: ## ESLint
	pnpm run lint

test: ## 单元测试(Vitest;不连网、不连真实引擎)
	pnpm run test

agents-smoke: ## 外部 Agent 全链路冒烟(fixture 假 Agent;零凭据、无需真实 CLI)
	pnpm run agents-smoke

fleet-smoke: ## HTTP+SSE 全回路冒烟(Host/信封/SSE 帧序/审批回路;零凭据)
	pnpm run fleet-smoke

engine-smoke: ## 引擎装载冒烟(需本机 dsh 0.3.0-rc.4;隔离 DSH_HOME,不碰 ~/.dsh)
	pnpm run engine-smoke

app-check: ## Flutter 静态检查与单测(app/;需要 Flutter SDK)
	cd app && flutter analyze && flutter test

app-build: ## 构建 Flutter Web 产物(app/build/web;server 静态下发的就是它)
	cd app && flutter build web

check: typecheck lint test agents-smoke fleet-smoke engine-smoke app-check app-build ## 质量闸门:server 类型 + lint + 测试 + Agent/HTTP/引擎冒烟,app analyze + test + build

start: ## 起服务(打印监听地址)
	pnpm run start
