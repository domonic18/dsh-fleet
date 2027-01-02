.DEFAULT_GOAL := help

PORT ?= 8899
FLEET_SSH_HOST ?= fleet-mini
FLEET_LOCAL_PORT ?= $(PORT)

.PHONY: help install typecheck lint test agents-smoke fleet-smoke engine-smoke desktop-smoke desktop-package desktop-install-smoke app-check app-build runner-build server-build check start tunnel deploy-staging

help: ## 列出所有可用目标
	@grep -E '^[a-zA-Z_-]+:.*?## ' $(MAKEFILE_LIST) | awk 'BEGIN {FS = ":.*?## "}; {printf "  \033[36m%-16s\033[0m %s\n", $$1, $$2}'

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
	@for f in $$(find app/lib app/test -name '*.dart'); do n=$$(wc -l < "$$f"); if [ "$$n" -gt 350 ]; then echo "Dart 文件超过 350 行: $$f ($$n 行)"; exit 1; fi; done
	cd app && dart format --output=none --set-exit-if-changed lib test

app-build: ## 构建 Flutter Web 产物(app/build/web;server 静态下发的就是它)
	cd app && flutter build web

runner-build: ## 远端 runner 单文件打包(dist/runner/fleet-runner.mjs;esbuild,版本 define 注入)
	pnpm run runner-build

server-build: ## 桌面完整服务端单文件打包(dist/server/fleet-server.mjs)
	pnpm run server-build

desktop-smoke: ## 桌面模式打包与鉴权冒烟(裸 node 跑单文件包+token+host.json;零凭据)
	pnpm run desktop-smoke

desktop-package: ## 桌面 macOS DMG 打包(内置钉版精简 Node;需完整 Xcode;默认 ad-hoc,正式签名用 FLEET_MAC_IDENTITY/FLEET_MAC_NOTARY_PROFILE)
	pnpm run desktop-package

desktop-install-smoke: ## 桌面 DMG 真安装冒烟(挂只读 DMG 安装启动+验内置 Node+强杀宿主验看门狗回收;macOS)
	pnpm run desktop-install-smoke

check: typecheck lint test agents-smoke fleet-smoke engine-smoke desktop-smoke app-check app-build runner-build server-build ## 质量闸门:server 类型 + lint + 测试 + Agent/HTTP/引擎/桌面冒烟,app analyze + test + build

start: ## 起服务(固定 127.0.0.1:$(PORT),PORT= 可改)
	FLEET_COMMIT=$$(git rev-parse --short HEAD 2>/dev/null) PORT=$(PORT) pnpm run start

tunnel: ## SSH 隧道到 mini 测试环境(主机别名 FLEET_SSH_HOST 走 ~/.ssh/config;浏览器开 127.0.0.1:$(FLEET_LOCAL_PORT))
	ssh -N -o ServerAliveInterval=30 -o ServerAliveCountMax=3 -L $(FLEET_LOCAL_PORT):127.0.0.1:$(PORT) $(FLEET_SSH_HOST)

deploy-staging: ## 部署测试环境(mini 本机跑;develop 合并的 CI 部署也是它)
	scripts/deploy-staging.sh
