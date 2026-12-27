.DEFAULT_GOAL := help

.PHONY: help install typecheck lint test app-check check start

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

app-check: ## Flutter 静态检查与单测(app/;需要 Flutter SDK)
	cd app && flutter analyze && flutter test

check: typecheck lint test app-check ## 质量闸门:server 类型 + lint + 测试,app analyze + test

start: ## 起服务(打印监听地址)
	pnpm run start
