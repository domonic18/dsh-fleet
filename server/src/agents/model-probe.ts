import { spawn as nodeSpawn } from "node:child_process";
import { buildDriverArgs } from "./args.js";
import { createLineBuffer } from "./line-buffer.js";
import { codexInitializeParams } from "./protocol/codex-helpers.js";
import { classifyMessage, notification, parseJsonLine, request, rpcErrorMessage } from "./protocol/jsonrpc.js";
import type { AgentEntry, AgentModel } from "./types.js";

const TTL_MS = 10 * 60 * 1000;
const TIMEOUT_MS = 5000;
const TERM_GRACE_MS = 500;
const INITIALIZE_ID = 1;
const MODEL_LIST_ID = 2;

export interface ProbeProcess {
  stdin: { write(line: string): unknown; end(): void } | null;
  stdout: { setEncoding(encoding: string): unknown; on(event: "data", listener: (chunk: string) => void): unknown } | null;
  on(event: "error", listener: (error: Error) => void): unknown;
  on(event: "close", listener: () => void): unknown;
  kill(signal?: NodeJS.Signals): void;
  exitCode: number | null;
  signalCode: NodeJS.Signals | null;
}

export type SpawnFn = (command: string, args: string[]) => ProbeProcess;

export interface ModelProbe {
  listModels(entry: AgentEntry): Promise<AgentModel[]>;
}

export interface ModelProbeOptions {
  spawn?: SpawnFn;
  now?(): number;
  timeoutMs?: number;
}

function defaultSpawn(command: string, args: string[]): ProbeProcess {
  return nodeSpawn(command, args, { env: process.env, stdio: ["pipe", "pipe", "ignore"] }) as unknown as ProbeProcess;
}

// model/list 属 experimentalApi，响应形状可能变：result.data ?? result 裸数组，id/model 双取，过滤 hidden
// 形状无法识别时抛错而非返回空——空数组会被缓存且绕过静态回退
export function parseModelList(result: unknown): AgentModel[] {
  const raw =
    result !== null && typeof result === "object" && !Array.isArray(result)
      ? ((result as Record<string, unknown>)["data"] ?? result)
      : result;
  if (!Array.isArray(raw)) throw new Error("model/list 响应形状无法识别");
  const models: AgentModel[] = [];
  for (const item of raw) {
    if (item === null || typeof item !== "object") continue;
    const record = item as Record<string, unknown>;
    if (record["hidden"] === true) continue;
    const id = [record["id"], record["model"]].find((value): value is string => typeof value === "string" && value.length > 0);
    if (id === undefined) continue;
    const model: AgentModel = { id };
    const label = [record["displayName"], record["label"]].find((value): value is string => typeof value === "string" && value.length > 0);
    if (label !== undefined) model.label = label;
    models.push(model);
  }
  return models;
}

export function createModelProbe(options: ModelProbeOptions = {}): ModelProbe {  const spawnFn = options.spawn ?? defaultSpawn;
  const now = options.now ?? ((): number => Date.now());
  const timeoutMs = options.timeoutMs ?? TIMEOUT_MS;
  const cache = new Map<string, { at: number; models: AgentModel[] }>();
  const inflight = new Map<string, Promise<AgentModel[]>>();

  function shutdown(child: ProbeProcess): void {
    try {
      child.stdin?.end();
    } catch {
      /* stdin 已关闭 */
    }
    if (child.exitCode !== null || child.signalCode !== null) return;
    const exited = (): boolean => child.exitCode !== null || child.signalCode !== null;
    const timer = setTimeout(() => {
      if (exited()) return;
      try {
        child.kill("SIGTERM");
      } catch {
        /* 进程已退出 */
      }
      const killer = setTimeout(() => {
        if (exited()) return;
        try {
          child.kill("SIGKILL");
        } catch {
          /* 进程已退出 */
        }
      }, TERM_GRACE_MS);
      killer.unref();
    }, TERM_GRACE_MS);
    timer.unref();
  }

  function probeOnce(entry: AgentEntry): Promise<AgentModel[]> {
    return new Promise((resolve, reject) => {
      let child: ProbeProcess;
      try {
        child = spawnFn(entry.command, buildDriverArgs("codex", entry));
      } catch (error) {
        reject(error instanceof Error ? error : new Error(String(error)));
        return;
      }
      let settled = false;
      const timer = setTimeout(() => {
        finish(new Error("model/list 探测超时"));
      }, timeoutMs);
      timer.unref();
      function finish(error?: Error, models: AgentModel[] = []): void {
        if (settled) return;
        settled = true;
        clearTimeout(timer);
        shutdown(child);
        if (error !== undefined) reject(error);
        else resolve(models);
      }
      const write = (line: string): void => {
        try {
          child.stdin?.write(`${line}\n`);
        } catch {
          /* stdin 已关闭 */
        }
      };
      const lines = createLineBuffer((line) => {
        const message = parseJsonLine(line);
        if (message === undefined) return;
        const classified = classifyMessage(message);
        if (classified.kind !== "response") return;
        if (classified.id === INITIALIZE_ID) {
          if (classified.error !== undefined && classified.error !== null) {
            finish(new Error(`initialize 失败：${rpcErrorMessage(classified.error)}`));
            return;
          }
          write(notification("initialized", {}));
          write(request(MODEL_LIST_ID, "model/list", {}));
        } else if (classified.id === MODEL_LIST_ID) {
          if (classified.error !== undefined && classified.error !== null) {
            finish(new Error(`model/list 失败：${rpcErrorMessage(classified.error)}`));
            return;
          }
          try {
            finish(undefined, parseModelList(classified.result));
          } catch (error) {
            finish(error instanceof Error ? error : new Error(String(error)));
          }
        }
      });
      if (child.stdout !== null) {
        child.stdout.setEncoding("utf8");
        child.stdout.on("data", (chunk) => lines.push(chunk));
      }
      child.on("error", (error) => finish(error));
      // 进程退出前可能留一条未换行的响应，先冲线缓冲再判提前退出
      child.on("close", () => {
        lines.flush();
        finish(new Error("codex 进程提前退出"));
      });
      write(request(INITIALIZE_ID, "initialize", codexInitializeParams()));
    });
  }

  // TTL 缓存 + 单飞；失败不缓存，下一次调用重试
  async function listModels(entry: AgentEntry): Promise<AgentModel[]> {
    const key = JSON.stringify([entry.command, entry.args]);
    const cached = cache.get(key);
    if (cached !== undefined && now() - cached.at < TTL_MS) return cached.models;
    const pending = inflight.get(key);
    if (pending !== undefined) return pending;
    const task = probeOnce(entry)
      .then((models) => {
        cache.set(key, { at: now(), models });
        return models;
      })
      .finally(() => {
        inflight.delete(key);
      });
    inflight.set(key, task);
    return task;
  }

  return { listModels };
}
