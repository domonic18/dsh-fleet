.DEFAULT_GOAL := help

.PHONY: help install typecheck lint test agents-smoke engine-smoke app-check check start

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

engine-smoke: ## 引擎装载冒烟(需本机 dsh 0.3.0-rc.4;隔离 DSH_HOME,不碰 ~/.dsh)
	pnpm run engine-smoke

app-check: ## Flutter 静态检查与单测(app/;需要 Flutter SDK)
	cd app && flutter analyze && flutter test

check: typecheck lint test agents-smoke engine-smoke app-check ## 质量闸门:server 类型 + lint + 测试 + Agent/引擎冒烟,app analyze + test

start: ## 起服务(打印监听地址)
	pnpm run start
