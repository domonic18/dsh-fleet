import { DshClient } from "../dsh-client/client.js";
import type { SessionRef } from "../dsh-client/client.js";
import type { EngineSessionItem } from "../dsh-client/types.js";
import { trackWorkspace } from "../dsh-client/workspace-tracker.js";
import type { WorkspaceSets } from "../dsh-client/workspace-tracker.js";
import type { EngineState } from "../engine/engine.js";
import type { EngineInfo, EngineInfoProbe } from "../engine/info.js";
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
  title?: string;
  pinned?: boolean;
}

export interface SessionsResult {
  sessions: SessionSummary[];
  source: "engine" | "registry";
}

// engineInfo（版本/路径/安装来源）由组合根注入、与引擎是否启动无关：没注入探测（冒烟/领养端点）不带键，未装 dsh 时是空对象
export interface DshState extends SessionsResult {
  engine: EngineState;
  engineInfo?: EngineInfo;
}

export interface DshBridgeOptions {
  engine?: EngineLike;
  endpoint?: DshEndpoint;
  engineInfo?: EngineInfoProbe;
  warn?(message: string): void;
}

export interface DshBridge {
  client(): Promise<DshClient>;
  followClient(): Promise<DshClient>;
  engineState(): EngineState;
  state(): Promise<DshState>;
  sessions(): Promise<SessionsResult>;
  registerSession(ref: SessionRef): void;
  renameSession(sessionId: string, title: string): Promise<string>;
  archiveSession(sessionId: string): Promise<void>;
  unarchiveSession(sessionId: string): Promise<void>;
  pinSession(sessionId: string, pinned: boolean): Promise<void>;
  dispose(): void;
}

// Engine 不暴露 port/token：要么领养外部端点（engine-smoke/单测），要么经 engine.start() 拿到并记下
export function createDshBridge(options: DshBridgeOptions = {}): DshBridge {
  const { engine, engineInfo, warn } = options;
  const adopted = options.endpoint;
  let recorded: DshEndpoint | undefined;
  let booting: Promise<DshEndpoint> | undefined;
  let cached: DshClient | undefined;
  let connecting: Promise<DshClient> | undefined;
  let listSupported: boolean | undefined;
  let workspace: WorkspaceSets | undefined;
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
        workspace = trackWorkspace(live);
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

  function isArchived(sessionId: string): boolean {
    return workspace?.archived.has(sessionId) ?? false;
  }

  function registryResult(): SessionsResult {
    return { sessions: [...registry.values()].filter((session) => !isArchived(session.sessionId)), source: "registry" };
  }

  function toSummary(item: EngineSessionItem, pinned: boolean): SessionSummary {
    const title = item.projections?.values?.title;
    return {
      sessionId: item.sessionId,
      ...(typeof item.cwd === "string" && item.cwd.length > 0 ? { cwd: item.cwd } : {}),
      ...(typeof title === "string" && title.length > 0 ? { title } : {}),
      ...(pinned ? { pinned: true } : {}),
    };
  }

  // session/list 不一定存在：首次拿到活 client 探测一次，失败即永久回退注册表；
  // 归档的会话仍会出现在引擎 list 里，按 workspace/follow 的集合过滤（首帧最多等 3s）
  async function listSessions(live: DshClient): Promise<SessionsResult> {
    if (listSupported === false) return registryResult();
    try {
      const items = await live.listSessions();
      listSupported = true;
      await workspace?.ready();
      const merged = new Map<string, SessionSummary>();
      for (const item of items) {
        if (isArchived(item.sessionId)) continue;
        merged.set(item.sessionId, toSummary(item, workspace?.pinned.has(item.sessionId) ?? false));
      }
      for (const [sessionId, session] of registry) {
        if (!merged.has(sessionId) && !isArchived(sessionId)) merged.set(sessionId, session);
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

  // 会话管理走共享 client；归档/置顶响应带全量集合，直接写回省得等 follow 帧
  async function withClient<T>(run: (live: DshClient, sets: WorkspaceSets | undefined) => Promise<T>): Promise<T> {
    const live = await client();
    return run(live, workspace);
  }

  function renameSession(sessionId: string, title: string): Promise<string> {
    return withClient((live) => live.renameSession(sessionId, title));
  }

  function archiveSession(sessionId: string): Promise<void> {
    return withClient(async (live, sets) => {
      sets?.setArchived(await live.archiveSession(sessionId));
    });
  }

  function unarchiveSession(sessionId: string): Promise<void> {
    return withClient(async (live, sets) => {
      sets?.setArchived(await live.unarchiveSession(sessionId));
    });
  }

  function pinSession(sessionId: string, pinned: boolean): Promise<void> {
    return withClient(async (live, sets) => {
      sets?.setPinned(await live.pinSession(sessionId, pinned));
    });
  }

  // state 永不降级：有活 client 走引擎路径（失败回注册表），没有也不触发启动；引擎信息与启动状态无关，一并下发
  async function state(): Promise<DshState> {
    const info = engineInfo === undefined ? {} : { engineInfo: await engineInfo() };
    if (cached !== undefined && cached.deadReason === undefined) {
      try {
        return { engine: engineState(), ...info, ...(await listSessions(cached)) };
      } catch {
        /* 引擎路径失败，降级注册表 */
      }
    }
    return { engine: engineState(), ...info, ...registryResult() };
  }

  function registerSession(ref: SessionRef): void {
    registry.set(ref.sessionId, ref.cwd === undefined ? { sessionId: ref.sessionId } : { sessionId: ref.sessionId, cwd: ref.cwd });
  }

  function dispose(): void {
    disposed = true;
    cached?.close();
    cached = undefined;
    workspace = undefined;
  }

  return {
    client,
    followClient,
    engineState,
    state,
    sessions,
    registerSession,
    renameSession,
    archiveSession,
    unarchiveSession,
    pinSession,
    dispose,
  };
}
