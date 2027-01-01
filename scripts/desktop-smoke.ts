// L2 冒烟：桌面模式服务端单文件包（esbuild 产物无 node_modules 裸 node 运行 + 随机端口 + token 门禁 + host.json 生命周期）
import { spawn } from "node:child_process";
import { existsSync, mkdirSync, mkdtempSync, readFileSync, rmSync, statSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";
import { buildServerBundle } from "./build-server.js";
import { assert, raw } from "./smoke/http-helpers.js";

async function until<T>(load: () => Promise<T>, ok: (value: T) => boolean, timeoutMs: number, what: string): Promise<T> {
  const deadline = Date.now() + timeoutMs;
  for (;;) {
    try {
      const value = await load();
      if (ok(value)) return value;
    } catch {
      // 进程尚未监听，继续轮询
    }
    if (Date.now() > deadline) throw new Error(`等待超时：${what}`);
    await new Promise((resolve) => setTimeout(resolve, 150));
  }
}

async function main(): Promise<void> {
  const root = mkdtempSync(join(tmpdir(), "fleet-desktop-smoke-"));
  const bundleDir = join(root, "bundle");
  const runDir = join(root, "run"); // 独立 cwd，确保不能借用仓库 node_modules
  const homeDir = join(root, "home");
  const dataDir = join(root, "data");
  const staticDir = join(root, "web");
  mkdirSync(runDir, { recursive: true });
  mkdirSync(homeDir, { recursive: true });
  mkdirSync(staticDir, { recursive: true });
  writeFileSync(join(staticDir, "index.html"), "<html>desktop-smoke-ok</html>");

  const bundle = await buildServerBundle(join(bundleDir, "fleet-server.mjs"));
  const hostFile = join(root, "desktop", "host.json");
  const child = spawn(process.execPath, [bundle], {
    cwd: runDir,
    stdio: ["ignore", "pipe", "pipe"],
    env: {
      ...process.env,
      HOME: homeDir,
      PORT: "0",
      FLEET_DESKTOP: "1",
      FLEET_DATA_DIR: dataDir,
      FLEET_HOST_FILE: hostFile,
      FLEET_STATIC_DIR: staticDir,
    },
  });
  let stderrTail = "";
  child.stderr?.setEncoding("utf8").on("data", (chunk: string) => {
    stderrTail = (stderrTail + chunk).slice(-2000);
  });

  try {
    const host = await until(
      async () => JSON.parse(readFileSync(hostFile, "utf8")) as { port: number; token: string; pid: number; version: string },
      (h) => typeof h.port === "number" && h.port > 0 && typeof h.token === "string" && h.token.length >= 32,
      15_000,
      "桌面 host.json 写入",
    );
    const base = new URL(`http://127.0.0.1:${host.port}/`);
    assert(host.pid === child.pid, "① host.json 记录的 pid 是桌面子进程 pid");
    if (process.platform !== "win32") {
      assert((statSync(hostFile).mode & 0o777) === 0o600, "② host.json 权限为 0600");
    }

    const health = await raw(base, "GET", "/api/healthz");
    assert(health.status === 200 && typeof JSON.parse(health.text).version === "string", "③ healthz 免令牌可达");

    const denied = await fetch(new URL("/api/agents/state", base));
    assert(denied.status === 401 && denied.headers.get("access-control-allow-origin") === null, "④ 未带 token 的 API 返回 401 且无 CORS 头");
    const wrongToken = await raw(base, "GET", "/api/agents/state", { "x-fleet-token": "wrong-token" });
    assert(wrongToken.status === 401, "⑤ 错误 token 返回 401");

    const token = host.token;
    const state = await raw(base, "GET", "/api/agents/state", { "x-fleet-token": token });
    assert(state.status === 200 && Array.isArray(JSON.parse(state.text).workspaces), "⑥ 正确 token 可读写会话目录");

    const channels = await raw(base, "GET", "/api/im/channels", { "x-fleet-token": token });
    assert(channels.status === 200 && Array.isArray(JSON.parse(channels.text).channels), "⑦ IM 通道路由在桌面模式下开放");

    const page = await raw(base, "GET", "/", {}, undefined);
    assert(page.status === 200 && page.text.includes("desktop-smoke-ok"), "⑧ FLEET_STATIC_DIR 指定静态目录生效");

    child.kill("SIGTERM");
    await new Promise<void>((resolve, reject) => {
      const timer = setTimeout(() => reject(new Error(`SIGTERM 后未在 10s 内退出：${stderrTail}`)), 10_000);
      child.once("exit", () => {
        clearTimeout(timer);
        resolve();
      });
    });
    assert(!existsSync(hostFile), "⑨ 优雅停机清理 host.json");

    // ⑩ 宿主 App 被强退（父 pid 消失、来不及发信号）：服务端看门狗自行停机收尾
    const hostFile2 = join(root, "desktop2", "host.json");
    const parent = spawn(process.execPath, ["-e", "setTimeout(() => process.exit(0), 1500)"], { stdio: "ignore" });
    const child2 = spawn(process.execPath, [bundle], {
      cwd: runDir,
      stdio: ["ignore", "ignore", "ignore"],
      env: {
        ...process.env,
        HOME: homeDir,
        PORT: "0",
        FLEET_DESKTOP: "1",
        FLEET_DATA_DIR: join(root, "data2"),
        FLEET_HOST_FILE: hostFile2,
        FLEET_PARENT_PID: String(parent.pid),
      },
    });
    await until(() => Promise.resolve(existsSync(hostFile2)), (yes) => yes, 15_000, "第二实例 host.json 写入");
    await new Promise<void>((resolve, reject) => {
      const timer = setTimeout(() => reject(new Error("父进程退出后 20s 内桌面服务未自行退出")), 20_000);
      child2.once("exit", () => {
        clearTimeout(timer);
        resolve();
      });
    });
    assert(!existsSync(hostFile2), "⑩ 父进程消失后看门狗触发服务端自停并清理 host.json");
  } finally {
    if (child.exitCode === null && child.signalCode === null) child.kill("SIGKILL");
    // 防测试兜底检查
    rmSync(root, { recursive: true, force: true });
  }
  console.log("desktop-smoke: 全部断言通过");
}

main().catch((error: unknown) => {
  console.error("desktop-smoke 失败：", error);
  process.exitCode = 1;
});
