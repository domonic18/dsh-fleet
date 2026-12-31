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

// 非交互 ssh 的 PATH 不含 Homebrew / nvm 等只在交互或登录 shell 里注入的目录：依次试 PATH、常见安装位置、登录 shell
const NODE_CANDIDATES = ["node", "/opt/homebrew/bin/node", "/usr/local/bin/node", "~/.volta/bin/node", "~/.local/bin/node"];
const NODE_PATH = /^[A-Za-z0-9_./~-]{1,200}$/;
const NODE_MIN_MAJOR = 22;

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

  async function probe(device: DeviceRecord): Promise<RemoteHost | undefined> {
    const result = await exec(device, `cat ${HOST_JSON}`);
    if (result.code !== 0) return undefined;
    return parseHost(result.stdout);
  }

  async function alive(device: DeviceRecord, host: RemoteHost): Promise<boolean> {
    const result = await exec(device, `kill -0 ${host.pid}`);
    return result.code === 0;
  }

  async function versionOk(device: DeviceRecord, node: string): Promise<{ ok: boolean; output: string; sshFailure?: string }> {
    const result = await exec(device, `${node} --version`);
    const major = parseNodeMajor(result.stdout);
    const tail = result.stderr.trim().split("\n").pop()?.trim().slice(0, 200) ?? "";
    // ssh 自身失败退出码 255（认证被拒 / 主机指纹未接受 / 连接不通）；127 / 126 才是远端 shell 找不到命令
    const sshFailure = result.code === 255 && tail.length > 0 ? tail : undefined;
    return { ok: result.code === 0 && major !== undefined && major >= NODE_MIN_MAJOR, output: result.stdout.trim() || "未知", ...(sshFailure === undefined ? {} : { sshFailure }) };
  }

  // 返回可用的 node 启动命令（绝对路径或 node）；找不到或版本过低抛 502
  async function resolveNode(device: DeviceRecord): Promise<string> {
    let lowVersion: string | undefined;
    let firstFailure: string | undefined;
    for (const candidate of NODE_CANDIDATES) {
      const { ok, output, sshFailure } = await versionOk(device, candidate);
      if (sshFailure !== undefined) {
        firstFailure = sshFailure;
        break;
      }
      if (ok) return candidate;
      if (output !== "未知") lowVersion ??= output;
    }
    if (firstFailure !== undefined) throw new StatusError(502, `SSH 认证或连接失败：${firstFailure}`);
    for (const shell of ["zsh", "bash"]) {
      const found = await exec(device, `${shell} -lc 'command -v node'`);
      if (found.code !== 0) continue;
      const path = found.stdout.trim().split("\n").pop()?.trim() ?? "";
      if (!NODE_PATH.test(path)) continue;
      const { ok, output } = await versionOk(device, path);
      if (ok) return path;
      if (output !== "未知") lowVersion ??= output;
    }
    if (lowVersion !== undefined) throw new StatusError(502, `远端 Node.js 版本过低（需要 ≥ ${NODE_MIN_MAJOR}，当前 ${lowVersion}）`);
    throw new StatusError(502, "远端未检测到 Node.js（需要 ≥ 22；非交互 ssh 看不到 Homebrew / nvm 装的 node，请软链到 /usr/local/bin 或确认已安装）");
  }

  return {
    // 返回远端 runner 实际监听端口（连接失败的排查文案不含任何秘密）
    async ensure(device: DeviceRecord): Promise<number> {
      const node = await resolveNode(device);

      const current = await probe(device);
      if (current?.version === version && (await alive(device, current))) return current.port;

      let bundle: Buffer;
      try {
        bundle = await readBundle(bundlePath);
      } catch {
        throw new StatusError(500, "runner 包未构建：先执行 make runner-build");
      }
      const hash = createHash("sha256").update(bundle).digest("hex").slice(0, 16);
      const dir = `~/.dsh-fleet/runner/versions/${hash}`;
      const upload = await exec(device, `mkdir -p ${dir} && cat > ${dir}/fleet-runner.mjs`, { input: bundle, timeoutMs: 120_000 });
      if (upload.code !== 0) throw new StatusError(502, `runner 上传失败：${upload.stderr.trim().slice(0, 200)}`);
      const start = await exec(device, `FLEET_RUNNER=1 nohup ${node} ${dir}/fleet-runner.mjs > ~/.dsh-fleet/runner/last-run.log 2>&1 &`);
      if (start.code !== 0) throw new StatusError(502, `runner 启动命令失败：${start.stderr.trim().slice(0, 200)}`);

      for (let attempt = 0; attempt < START_POLL_TIMES; attempt += 1) {
        const host = await probe(device);
        if (host?.version === version && (await alive(device, host))) return host.port;
        await sleep(500);
      }
      throw new StatusError(502, "runner 启动失败：请查看远端 ~/.dsh-fleet/runner/last-run.log");
    },
  };
}

export type RunnerInstaller = ReturnType<typeof createRunnerInstaller>;
