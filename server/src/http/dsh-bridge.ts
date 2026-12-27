import { DshClient } from "../dsh-client/client.js";
import type { SessionRef } from "../dsh-client/client.js";
import type { EngineState } from "../engine/engine.js";
import { HttpError } from "./errors.js";

export interface DshEndpoint {
  port: number;
  token: string;
}

export interface EngineLike {
  readonly state: EngineState;
  start(): Promise<DshEndpoint>;
}

export interface SessionSummary {
  sessionId: string;
  cwd?: string;
}

export interface SessionsResult {
  sessions: SessionSummary[];
  source: "engine" | "registry";
}

export interface DshState extends SessionsResult {
  engine: EngineState;
}

export interface DshBridgeOptions {
  engine?: EngineLike;
  endpoint?: DshEndpoint;
  warn?(message: string): void;
}

export interface DshBridge {
  client(): Promise<DshClient>;
  followClient(): Promise<DshClient>;
  engineState(): EngineState;
  state(): Promise<DshState>;
  sessions(): Promise<SessionsResult>;
  registerSession(ref: SessionRef): void;
  dispose(): void;
}

// Engine 不暴露 port/token：要么领养外部端点（engine-smoke/单测），要么经 engine.start() 拿到并记下
export function createDshBridge(options: DshBridgeOptions = {}): DshBridge {
  const { engine, warn } = options;
  const adopted = options.endpoint;
  let recorded: DshEndpoint | undefined;
  let booting: Promise<DshEndpoint> | undefined;
  let cached: DshClient | undefined;
  let connecting: Promise<DshClient> | undefined;
  let listSupported: boolean | undefined;
  let disposed = false;
  const registry = new Map<string, SessionSummary>();

  function engineState(): EngineState {
    if (engine !== undefined) return engine.state;
    return adopted === undefined ? "idle" : "ready";
  }

  function resolveEndpoint(): Promise<DshEndpoint> {
    if (adopted !== undefined) return Promise.resolve(adopted);
    if (engine === undefined) return Promise.reject(new Error("未配置 dsh 引擎"));
    if (engine.state === "ready" && recorded !== undefined) return Promise.resolve(recorded);
    // 并发请求共享同一次启动，失败不缓存
    if (booting === undefined) {
      booting = engine
        .start()
        .then((running) => {
          recorded = running;
          return running;
        })
        .finally(() => {
          booting = undefined;
        });
    }
    return booting;
  }

  function unavailable(error: unknown): HttpError {
    warn?.(`dsh 引擎不可用：${error instanceof Error ? error.message : String(error)}`);
    return new HttpError(503, "dsh 引擎不可用", { cause: error });
  }

  function client(): Promise<DshClient> {
    if (disposed) return Promise.reject(new HttpError(503, "dsh 桥已停用"));
    if (cached !== undefined && cached.deadReason === undefined) return Promise.resolve(cached);
    if (connecting === undefined) {
      connecting = (async () => {
        const target = await resolveEndpoint();
        const live = await DshClient.connect(target.port, target.token);
        cached = live;
        return live;
      })()
        .catch((error: unknown) => {
          throw unavailable(error);
        })
        .finally(() => {
          connecting = undefined;
        });
    }
    return connecting;
  }

  // 每条 follow 流独立一条连接：SSE 断连时 close() 即让引擎释放整条流
  async function followClient(): Promise<DshClient> {
    if (disposed) throw new HttpError(503, "dsh 桥已停用");
    try {
      if (connecting !== undefined) await connecting;
      const target = await resolveEndpoint();
      return await DshClient.connect(target.port, target.token);
    } catch (error) {
      if (error instanceof HttpError) throw error;
      throw unavailable(error);
    }
  }

  function registryResult(): SessionsResult {
    return { sessions: [...registry.values()], source: "registry" };
  }

  function parseEngineSessions(value: unknown): SessionSummary[] {
    if (!Array.isArray(value)) return [];
    const sessions: SessionSummary[] = [];
    for (const item of value) {
      if (item === null || typeof item !== "object") continue;
      const { sessionId, cwd } = item as { sessionId?: unknown; cwd?: unknown };
      if (typeof sessionId !== "string" || sessionId.length === 0) continue;
      sessions.push(typeof cwd === "string" && cwd.length > 0 ? { sessionId, cwd } : { sessionId });
    }
    return sessions;
  }

  // session/list 不一定存在：首次拿到活 client 探测一次，抛任何异常即永久回退注册表
  async function listSessions(live: DshClient): Promise<SessionsResult> {
    if (listSupported === false) return registryResult();
    try {
      const value = await live.call("session/list", { request: {} });
      if (listSupported === undefined) listSupported = Array.isArray(value);
      if (!Array.isArray(value)) return registryResult();
      const merged = new Map<string, SessionSummary>();
      for (const session of parseEngineSessions(value)) merged.set(session.sessionId, session);
      for (const [sessionId, session] of registry) {
        if (!merged.has(sessionId)) merged.set(sessionId, session);
      }
      return { sessions: [...merged.values()], source: "engine" };
    } catch (error) {
      if (listSupported === undefined) {
        listSupported = false;
        return registryResult();
      }
      throw error;
    }
  }

  async function sessions(): Promise<SessionsResult> {
    return listSessions(await client());
  }

  // state 永不降级：有活 client 走引擎路径（失败回注册表），没有也不触发启动
  async function state(): Promise<DshState> {
    if (cached !== undefined && cached.deadReason === undefined) {
      try {
        return { engine: engineState(), ...(await listSessions(cached)) };
      } catch {
        /* 引擎路径失败，降级注册表 */
      }
    }
    return { engine: engineState(), ...registryResult() };
  }

  function registerSession(ref: SessionRef): void {
    registry.set(ref.sessionId, ref.cwd === undefined ? { sessionId: ref.sessionId } : { sessionId: ref.sessionId, cwd: ref.cwd });
  }

  function dispose(): void {
    disposed = true;
    cached?.close();
    cached = undefined;
  }

  return { client, followClient, engineState, state, sessions, registerSession, dispose };
}
