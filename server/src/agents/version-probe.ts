import { defaultProbeSpawn, shutdownProbeProcess } from "./probe-process.js";
import type { ProbeProcess, SpawnFn } from "./probe-process.js";
import type { AgentEntry, AgentKind } from "./types.js";

const TTL_MS = 10 * 60 * 1000;
const TIMEOUT_MS = 5000;
const MAX_OUTPUT_CHARS = 4096;

// 只有 claude / codex 的 --version 输出可识别；自定义与 ACP 条目不探测不显示
const VERSION_PROBE_KINDS: ReadonlySet<AgentKind> = new Set(["claude-code", "codex"]);

export interface VersionProbe {
  version(entry: AgentEntry): Promise<string>;
}

export interface VersionProbeOptions {
  spawn?: SpawnFn;
  now?(): number;
  timeoutMs?: number;
}

// claude 输出「2.1.123 (Claude Code)」、codex 输出「codex-cli 0.180.0」，统一取首个版本号 token
export function parseVersionOutput(output: string): string | undefined {
  for (const raw of output.split(/\r?\n/)) {
    const match = /\d+\.\d+(?:\.\d+)?(?:[-+][0-9A-Za-z.-]+)?/.exec(raw.trim());
    if (match?.[0] !== undefined) return match[0];
  }
  return undefined;
}

export function createVersionProbe(options: VersionProbeOptions = {}): VersionProbe {
  const spawnFn = options.spawn ?? defaultProbeSpawn;
  const now = options.now ?? ((): number => Date.now());
  const timeoutMs = options.timeoutMs ?? TIMEOUT_MS;
  const cache = new Map<string, { at: number; version: string }>();
  const inflight = new Map<string, Promise<string>>();

  function probeOnce(entry: AgentEntry): Promise<string> {
    return new Promise((resolve, reject) => {
      let child: ProbeProcess;
      try {
        child = spawnFn(entry.command, ["--version"]);
      } catch (error) {
        reject(error instanceof Error ? error : new Error(String(error)));
        return;
      }
      let settled = false;
      let output = "";
      const timer = setTimeout(() => finish(new Error("版本探测超时")), timeoutMs);
      timer.unref();
      function finish(error?: Error, version = ""): void {
        if (settled) return;
        settled = true;
        clearTimeout(timer);
        shutdownProbeProcess(child);
        if (error !== undefined) reject(error);
        else resolve(version);
      }
      if (child.stdout !== null) {
        child.stdout.setEncoding("utf8");
        child.stdout.on("data", (chunk) => {
          if (output.length < MAX_OUTPUT_CHARS) output += chunk;
        });
      }
      child.on("error", (error) => finish(error));
      child.on("close", () => {
        if (settled) return;
        if (child.exitCode !== 0) {
          finish(new Error(`--version 退出码 ${String(child.exitCode ?? child.signalCode)}`));
          return;
        }
        const version = parseVersionOutput(output);
        if (version === undefined) {
          finish(new Error("--version 输出无法识别"));
          return;
        }
        finish(undefined, version);
      });
    });
  }

  // TTL 缓存 + 单飞；失败不缓存，下一次调用重试
  async function version(entry: AgentEntry): Promise<string> {
    if (!VERSION_PROBE_KINDS.has(entry.kind)) throw new Error("该 Agent 类型不探测版本");
    const key = entry.command;
    const cached = cache.get(key);
    if (cached !== undefined && now() - cached.at < TTL_MS) return cached.version;
    const pending = inflight.get(key);
    if (pending !== undefined) return pending;
    const task = probeOnce(entry)
      .then((value) => {
        cache.set(key, { at: now(), version: value });
        return value;
      })
      .finally(() => {
        inflight.delete(key);
      });
    inflight.set(key, task);
    return task;
  }

  return { version };
}
