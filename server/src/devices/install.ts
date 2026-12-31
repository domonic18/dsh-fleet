import { createHash } from "node:crypto";
import { readFile } from "node:fs/promises";
import { fileURLToPath } from "node:url";
import { StatusError } from "../shared/errors.js";
import { PACKAGE_VERSION } from "../shared/version.js";
import { sshExec } from "./ssh-exec.js";
import type { SshExec } from "./ssh-exec.js";
import type { DeviceRecord } from "./types.js";

const HOST_JSON = "~/.dsh-fleet/runner/host.json";
const START_POLL_TIMES = 20;

export function parseNodeMajor(output: string): number | undefined {
  const match = /v?(\d+)\./.exec(output.trim());
  return match === null ? undefined : Number(match[1]);
}

interface RemoteHost {
  version: string;
  port: number;
  pid: number;
}

function parseHost(text: string): RemoteHost | undefined {
  try {
    const value = JSON.parse(text) as Partial<RemoteHost>;
    if (typeof value.version !== "string" || typeof value.port !== "number" || typeof value.pid !== "number") return undefined;
    return { version: value.version, port: value.port, pid: value.pid };
  } catch {
    return undefined;
  }
}

export interface RunnerInstallerOptions {
  exec?: SshExec;
  version?: string;
  bundlePath?: string;
  readBundle?: (path: string) => Promise<Buffer>;
  sleep?: (ms: number) => Promise<void>;
}

// runner 自动安装/升级（对齐 dsh-Go agent-host 机制，代码自写）：只写远端 ~/.dsh-fleet/runner/，
// 版本合适且存活直接连；否则上传单文件包并启动。新版与旧版端口并存，旧版无连接后自行休眠退出（空闲切换）。
export function createRunnerInstaller(options: RunnerInstallerOptions = {}) {
  const exec = options.exec ?? sshExec;
  const version = options.version ?? PACKAGE_VERSION;
  const bundlePath = options.bundlePath ?? fileURLToPath(new URL("../../../dist/runner/fleet-runner.mjs", import.meta.url));
  const readBundle = options.readBundle ?? readFile;
  const sleep = options.sleep ?? ((ms: number) => new Promise<void>((resolve) => setTimeout(resolve, ms)));

  async function probe(alias: string): Promise<RemoteHost | undefined> {
    const result = await exec(alias, `cat ${HOST_JSON}`);
    if (result.code !== 0) return undefined;
    return parseHost(result.stdout);
  }

  async function alive(alias: string, host: RemoteHost): Promise<boolean> {
    const result = await exec(alias, `kill -0 ${host.pid}`);
    return result.code === 0;
  }

  return {
    // 返回远端 runner 实际监听端口（连接失败的排查文案不含任何秘密）
    async ensure(device: DeviceRecord): Promise<number> {
      const alias = device.sshHost;
      const node = await exec(alias, "node --version");
      if (node.code !== 0) throw new StatusError(502, "远端未检测到 Node.js（需要 ≥ 22）");
      const major = parseNodeMajor(node.stdout);
      if (major === undefined || major < 22) throw new StatusError(502, `远端 Node.js 版本过低（需要 ≥ 22，当前 ${node.stdout.trim() || "未知"}）`);

      const current = await probe(alias);
      if (current?.version === version && (await alive(alias, current))) return current.port;

      let bundle: Buffer;
      try {
        bundle = await readBundle(bundlePath);
      } catch {
        throw new StatusError(500, "runner 包未构建：先执行 make runner-build");
      }
      const hash = createHash("sha256").update(bundle).digest("hex").slice(0, 16);
      const dir = `~/.dsh-fleet/runner/versions/${hash}`;
      const upload = await exec(alias, `mkdir -p ${dir} && cat > ${dir}/fleet-runner.mjs`, { input: bundle, timeoutMs: 120_000 });
      if (upload.code !== 0) throw new StatusError(502, `runner 上传失败：${upload.stderr.trim().slice(0, 200)}`);
      const start = await exec(alias, `FLEET_RUNNER=1 nohup node ${dir}/fleet-runner.mjs > ~/.dsh-fleet/runner/last-run.log 2>&1 &`);
      if (start.code !== 0) throw new StatusError(502, `runner 启动命令失败：${start.stderr.trim().slice(0, 200)}`);

      for (let attempt = 0; attempt < START_POLL_TIMES; attempt += 1) {
        const host = await probe(alias);
        if (host?.version === version && (await alive(alias, host))) return host.port;
        await sleep(500);
      }
      throw new StatusError(502, "runner 启动失败：请查看远端 ~/.dsh-fleet/runner/last-run.log");
    },
  };
}

export type RunnerInstaller = ReturnType<typeof createRunnerInstaller>;
