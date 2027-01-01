import { randomBytes } from "node:crypto";
import { readFileSync } from "node:fs";
import { fileURLToPath } from "node:url";
import { resolve } from "node:path";
import { installSource } from "./agents/catalog.js";
import { createFsProbe } from "./agents/fs-list.js";
import { createAgentsService } from "./agents/service.js";
import { Engine } from "./engine/engine.js";
import { createEngineInfo } from "./engine/info.js";
import { createDeviceManager } from "./devices/manager.js";
import { createDeviceRegistry } from "./devices/registry.js";
import { createRunnerInstaller } from "./devices/install.js";
import { DEFAULT_RUNNER_PORT } from "./devices/types.js";
import { createDshBridge } from "./http/dsh-bridge.js";
import { listenWithFallback, writeRunnerHostFile } from "./runner/host-file.js";
import { startIdleSupervisor } from "./runner/idle.js";
import { createFleetServer, listen } from "./server.js";
import { createFsTable } from "./agents/store-fs.js";
import { createFeishuAdapter } from "./im/feishu/adapter.js";
import { createImService } from "./im/service.js";
import { newRunnerToken } from "./runner/token.js";
import { desktopHostFilePath, removeDesktopHostFileIfOwned, writeDesktopHostFile } from "./desktop/host-file.js";
import { startParentWatchdog } from "./desktop/watchdog.js";

function loadAgentsConfig(): unknown {
  const path = process.env.FLEET_AGENTS_CONFIG ?? "";
  if (path.length === 0) return undefined;
  return JSON.parse(readFileSync(path, "utf8")) as unknown;
}

// FLEET_RUNNER=1 = 远端被管理端：不服务 UI、不预热引擎、不管设备，监听默认端口（占用顺延）并写 host.json，空闲自动休眠
const runnerMode = process.env.FLEET_RUNNER === "1";
// FLEET_DESKTOP=1 = 桌面原生壳托管的完整服务：随机端口 + 每启动随机 token（host.json 0600），静态目录与数据目录可经 env 指定
const desktopMode = process.env.FLEET_DESKTOP === "1";
if (runnerMode && desktopMode) throw new Error("FLEET_RUNNER 与 FLEET_DESKTOP 不能同时开启");
// runner 的回环 API 令牌：写进远端 host.json（0600），管理端经 SSH 读取后随通道请求带上
const runnerToken = randomBytes(32).toString("hex");
const desktopToken = desktopMode ? newRunnerToken() : undefined;
const desktopHostFile = desktopMode ? desktopHostFilePath(process.env) : undefined;
const dataDirEnv = process.env.FLEET_DATA_DIR?.trim();

const agents = createAgentsService({ configAgents: loadAgentsConfig(), ...(dataDirEnv ? { dataDir: resolve(dataDirEnv) } : {}) });
const engine = new Engine();
const engineInfo = createEngineInfo({ commandPath: createFsProbe().commandPath, installSource: (path) => installSource(path, agents.dataDir) });
const dsh = createDshBridge({ engine, engineInfo, warn: (message) => console.warn(message) });
const staticDirEnv = process.env.FLEET_STATIC_DIR?.trim();
const staticDir = staticDirEnv ? resolve(staticDirEnv) : fileURLToPath(new URL("../../app/build/web", import.meta.url));
const devices = runnerMode
  ? undefined
  : (() => {
      const installer = createRunnerInstaller();
      return createDeviceManager({
        registry: createDeviceRegistry({ table: createFsTable({ dir: resolve(agents.dataDir, "../devices"), warn: (message) => console.warn(message) }), warn: (message) => console.warn(message) }),
        resolveRemotePort: (device) => installer.ensure(device),
      });
    })();
// IM 通道：只有非 runner 的完整服务才有；状态目录与 devices 同级（~/.dsh-fleet/data/im）
const im =
  runnerMode
    ? undefined
    : (() => {
        const dir = resolve(agents.dataDir, "../im");
        const feishu = createFeishuAdapter({ dir, warn: (message) => console.warn(message) });
        return { service: createImService({ agents, adapters: [feishu], warn: (message) => console.warn(message) }), feishu };
      })();

// 残留回合收尾完成前不开放外部请求与 IM 指令，防与修复过程并发改同一记录
await agents.ready;
// 已添加的设备随服务启动自动连接（失败只落设备状态）
devices?.connectAll();
if (im !== undefined) await im.service.start();
let idle: { activity(): void; stop(): void } | undefined;
const server = createFleetServer({
  agents,
  dsh,
  ...(devices === undefined ? {} : { devices }),
  ...(im === undefined ? {} : { im }),
  ...(runnerMode
    ? { onRequest: () => idle?.activity(), token: runnerToken }
    : { staticDir, ...(desktopToken !== undefined ? { token: desktopToken } : {}) }),
});
if (runnerMode) {
  idle = startIdleSupervisor({
    server,
    hasRunningTurns: () => agents.manager.listConversations().some((conversation) => conversation.status === "running"),
    onIdle: () => {
      void shutdown().then(() => process.exit(0));
    },
  });
}

const requested = Number(process.env.PORT ?? 0);
const requestedPort = Number.isInteger(requested) && requested > 0 ? requested : 0;
const url = runnerMode ? await listenWithFallback(server, requestedPort > 0 ? requestedPort : DEFAULT_RUNNER_PORT) : await listen(server, requestedPort);
console.log(`dsh-fleet ${runnerMode ? "runner" : "server"} listening on ${url.href}`);
if (runnerMode) await writeRunnerHostFile(Number(url.port), runnerToken);
if (desktopHostFile !== undefined && desktopToken !== undefined) {
  writeDesktopHostFile(desktopHostFile, Number(url.port), desktopToken);
  console.log(`FLEET_READY ${url.href}`);
  process.once("exit", () => removeDesktopHostFileIfOwned(desktopHostFile));
}
const parentPidEnv = Number(process.env.FLEET_PARENT_PID ?? 0);
const stopWatchdog = desktopMode && parentPidEnv > 0
  ? startParentWatchdog(parentPidEnv, () => {
      void shutdown().then(() => process.exit(0));
    })
  : undefined;


// 引擎预热不阻塞监听：没装 dsh 的机器照常服务 agents/静态，首个 /api/dsh 请求会重试启动；runner 不预热
if (!runnerMode) void dsh.client().catch(() => undefined);

let stopping = false;
async function shutdown(): Promise<void> {
  if (stopping) return;
  stopping = true;
  stopWatchdog?.();
  if (desktopHostFile !== undefined) removeDesktopHostFileIfOwned(desktopHostFile);
  idle?.stop();
  server.closeAllConnections();
  await new Promise((resolve) => server.close(() => resolve(null)));
  await im?.service.dispose();
  agents.dispose();
  await devices?.dispose();
  dsh.dispose();
  await engine.stop();
}

for (const signal of ["SIGINT", "SIGTERM"] as const) {
  process.on(signal, () => {
    void shutdown().then(
      () => process.exit(0),
      (error: unknown) => {
        console.error("停机异常：", error);
        process.exit(1);
      },
    );
  });
}
