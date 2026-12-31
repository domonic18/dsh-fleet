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
// runner 里 spawn 的 Agent CLI 走继承的 PATH，而非交互 ssh 的 PATH 只有系统目录（与 resolveNode 同理）：
// 末尾补上常见安装位置，不覆盖 ssh 环境里已有的项
const RUNNER_PATH = "$PATH:/opt/homebrew/bin:/usr/local/bin:$HOME/.local/bin:$HOME/.volta/bin";

export interface RemoteRunner {
  port: number;
  token: string;
}

interface RemoteHost extends RemoteRunner {
  version: string;
}

const HOST_TOKEN = /^[a-f0-9]{32,128}$/;

function parseHost(text: string): RemoteHost | undefined {
  try {
    const value = JSON.parse(text) as Partial<RemoteHost>;
    if (typeof value.version !== "string" || typeof value.token !== "string" || !HOST_TOKEN.test(value.token)) return undefined;
    if (typeof value.port !== "number" || !Number.isInteger(value.port) || value.port < 1 || value.port > 65535) return undefined;
    return { version: value.version, port: value.port, token: value.token };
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

  // 存活以远端 healthz 为准（pid 会复用、host.json 可能是崩溃残留）；期望版本经 argv 交给 node 比较，不拼进脚本
  async function alive(device: DeviceRecord, host: RemoteHost, node: string): Promise<boolean> {
    const probe = "fetch('http://127.0.0.1:" + host.port + "/api/healthz').then((r) => r.json()).then((b) => process.exit(b.version === process.argv[1] ? 0 : 1), () => process.exit(1))";
    const result = await exec(device, `${node} -e "${probe}" '${version}'`);
    return result.code === 0;
  }

  async function versionOk(device: DeviceRecord, node: string): Promise<{ ok: boolean; output: string; sshFailure?: string; noSsh?: boolean }> {
    const result = await exec(device, `${node} --version`);
    // 本机连 ssh 可执行文件都没有：code 为 null（spawn 失败），别把它当成「远端没装 node」
    if (result.code === null && result.stderr.includes("ENOENT")) return { ok: false, output: "未知", noSsh: true };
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
      const { ok, output, sshFailure, noSsh } = await versionOk(device, candidate);
      if (noSsh === true) throw new StatusError(500, "本机未找到 ssh 命令，无法连接远程设备");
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
    // 返回远端 runner 实际监听端口与访问令牌（连接失败的排查文案不含任何秘密）
    async ensure(device: DeviceRecord): Promise<RemoteRunner> {
      const node = await resolveNode(device);

      const current = await probe(device);
      if (current?.version === version && (await alive(device, current, node))) return { port: current.port, token: current.token };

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
      const start = await exec(device, `FLEET_RUNNER=1 PATH="${RUNNER_PATH}" nohup ${node} ${dir}/fleet-runner.mjs > ~/.dsh-fleet/runner/last-run.log 2>&1 &`);
      if (start.code !== 0) throw new StatusError(502, `runner 启动命令失败：${start.stderr.trim().slice(0, 200)}`);

      for (let attempt = 0; attempt < START_POLL_TIMES; attempt += 1) {
        const host = await probe(device);
        if (host?.version === version && (await alive(device, host, node))) return { port: host.port, token: host.token };
        await sleep(500);
      }
      throw new StatusError(502, "runner 启动失败：请查看远端 ~/.dsh-fleet/runner/last-run.log");
    },
  };
}

export type RunnerInstaller = ReturnType<typeof createRunnerInstaller>;
