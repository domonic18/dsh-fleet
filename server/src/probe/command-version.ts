import { defaultProbeSpawn, shutdownProbeProcess } from "./probe-process.js";
import type { ProbeProcess, SpawnFn } from "./probe-process.js";

const TTL_MS = 10 * 60 * 1000;
const TIMEOUT_MS = 5000;
const MAX_OUTPUT_CHARS = 4096;

export interface CommandVersionProbe {
  version(command: string): Promise<string>;
}

export interface CommandVersionOptions {
  spawn?: SpawnFn;
  now?(): number;
  timeoutMs?: number;
}

// claude 输出「2.1.123 (Claude Code)」、codex 输出「codex-cli 0.180.0」、dsh 只有一行「0.3.0-rc.4」，统一取首个版本号 token
export function parseVersionOutput(output: string): string | undefined {
  for (const raw of output.split(/\r?\n/)) {
    const match = /\d+\.\d+(?:\.\d+)?(?:[-+][0-9A-Za-z.-]+)?/.exec(raw.trim());
    if (match?.[0] !== undefined) return match[0];
  }
  return undefined;
}

export function createCommandVersionProbe(options: CommandVersionOptions = {}): CommandVersionProbe {
  const spawnFn = options.spawn ?? defaultProbeSpawn;
  const now = options.now ?? ((): number => Date.now());
  const timeoutMs = options.timeoutMs ?? TIMEOUT_MS;
  const cache = new Map<string, { at: number; version: string }>();
  const inflight = new Map<string, Promise<string>>();

  function probeOnce(command: string): Promise<string> {
    return new Promise((resolve, reject) => {
      let child: ProbeProcess;
      try {
        child = spawnFn(command, ["--version"]);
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
  async function version(command: string): Promise<string> {
    const cached = cache.get(command);
    if (cached !== undefined && now() - cached.at < TTL_MS) return cached.version;
    const pending = inflight.get(command);
    if (pending !== undefined) return pending;
    const task = probeOnce(command)
      .then((value) => {
        cache.set(command, { at: now(), version: value });
        return value;
      })
      .finally(() => {
        inflight.delete(command);
      });
    inflight.set(command, task);
    return task;
  }

  return { version };
}
