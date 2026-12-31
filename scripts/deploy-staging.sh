#!/bin/bash
# 测试环境部署唯一入口（mini 的 self-hosted runner 在 develop 合并后调用，也可手动 `make deploy-staging`）：
# 更新独立部署目录 → 装依赖 → 构建 Web 与 runner 包 → 重启常驻 launchd 服务（固定端口）。
# 不碰 ~/Code/dsh-fleet 开发副本；重启会杀服务里运行中的 agent 会话。
set -euo pipefail

REPO_URL="${FLEET_REPO_URL:-https://github.com/domonic18/dsh-fleet.git}"
BRANCH="${FLEET_BRANCH:-develop}"
STAGING_DIR="${FLEET_STAGING_DIR:-$HOME/Workspace/dsh-fleet-staging}"
PORT="${PORT:-8899}"
FLUTTER_DIR="${FLUTTER_DIR:-$HOME/development/flutter}"
LABEL="com.dsh-fleet.staging"
PLIST="$HOME/Library/LaunchAgents/$LABEL.plist"
LOG_DIR="$HOME/Library/Logs/$LABEL"
HOMEBREW_BIN="${HOMEBREW_BIN:-/opt/homebrew/bin}"

export PATH="$FLUTTER_DIR/bin:$HOMEBREW_BIN:$PATH"

if [ -d "$STAGING_DIR/.git" ]; then
  git -C "$STAGING_DIR" fetch -q origin "$BRANCH"
  git -C "$STAGING_DIR" checkout -q -B "$BRANCH" "origin/$BRANCH"
  git -C "$STAGING_DIR" reset -q --hard "origin/$BRANCH"
else
  mkdir -p "$(dirname "$STAGING_DIR")"
  git clone -q --branch "$BRANCH" "$REPO_URL" "$STAGING_DIR"
fi
COMMIT="$(git -C "$STAGING_DIR" rev-parse --short HEAD)"
echo "staging <- $BRANCH@$COMMIT"

(cd "$STAGING_DIR" && pnpm install --frozen-lockfile --silent)
(cd "$STAGING_DIR" && make app-build)
# M5：设备自动安装要把单文件 runner 包上传到远端，部署目录必须有 dist/runner
(cd "$STAGING_DIR" && pnpm run runner-build)
echo "$COMMIT $(date -u +%FT%TZ)" > "$STAGING_DIR/.deploy-commit"

mkdir -p "$LOG_DIR"
# plist 只在首次生成；launchd 仅 bootstrap 时读 env，改端口须删 plist 重跑
if [ ! -f "$PLIST" ]; then
  cat > "$PLIST" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
	<key>EnvironmentVariables</key>
	<dict>
		<key>PORT</key>
		<string>$PORT</string>
		<key>PATH</key>
		<string>$HOMEBREW_BIN:/usr/local/bin:/usr/bin:/bin:/usr/sbin:/sbin</string>
	</dict>
	<key>KeepAlive</key>
	<true/>
	<key>Label</key>
	<string>$LABEL</string>
	<key>ProcessType</key>
	<string>Interactive</string>
	<key>ProgramArguments</key>
	<array>
		<string>/bin/sh</string>
		<string>-c</string>
		<string>exec pnpm run start</string>
	</array>
	<key>RunAtLoad</key>
	<true/>
	<key>StandardErrorPath</key>
	<string>$LOG_DIR/server.stderr.log</string>
	<key>StandardOutPath</key>
	<string>$LOG_DIR/server.stdout.log</string>
	<key>WorkingDirectory</key>
	<string>$STAGING_DIR</string>
</dict>
</plist>
EOF
  echo "plist 已生成：$PLIST"
fi

UID_="$(id -u)"
if launchctl print "gui/$UID_/$LABEL" >/dev/null 2>&1; then
  launchctl kickstart -k "gui/$UID_/$LABEL"
else
  launchctl bootstrap "gui/$UID_" "$PLIST"
fi

for _ in $(seq 1 60); do
  curl -sf "http://127.0.0.1:$PORT/api/healthz" >/dev/null 2>&1 && break
  sleep 1
done
curl -sf "http://127.0.0.1:$PORT/api/healthz" >/dev/null || { echo "服务 60s 内未就绪，看 $LOG_DIR/server.stderr.log" >&2; exit 1; }
echo "deployed $BRANCH@$COMMIT → http://127.0.0.1:$PORT/"
