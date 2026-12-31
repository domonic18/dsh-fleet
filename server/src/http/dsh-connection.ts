import { DshClient } from "../dsh-client/client.js";
import { trackWorkspace } from "../dsh-client/workspace-tracker.js";
import type { WorkspaceSets } from "../dsh-client/workspace-tracker.js";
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

export interface DshConnectionOptions {
  engine?: EngineLike;
  endpoint?: DshEndpoint;
  warn?(message: string): void;
}

export interface DshConnection {
  client(): Promise<DshClient>;
  followClient(): Promise<DshClient>;
  // 共享 client 还活着时直接给（不触发连接）；state 用它判断能不能走引擎路径
  live(): DshClient | undefined;
  // 共享 client 上的归档/置顶集合（还没连上时 undefined）
  workspace(): WorkspaceSets | undefined;
  engineState(): EngineState;
  dispose(): void;
}

// 端点生命周期：Engine 不暴露 port/token，要么领养外部端点（engine-smoke/单测），要么经 engine.start() 拿到并记下；
// 共享 client 单条连接多路复用，死了下次调用重建；follow 流每条独立一条连接
export function createDshConnection(options: DshConnectionOptions = {}): DshConnection {
  const { engine, warn } = options;
  const adopted = options.endpoint;
  let recorded: DshEndpoint | undefined;
  let booting: Promise<DshEndpoint> | undefined;
  let cached: DshClient | undefined;
  let connecting: Promise<DshClient> | undefined;
  let workspace: WorkspaceSets | undefined;
  let disposed = false;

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

  function live(): DshClient | undefined {
    return cached !== undefined && cached.deadReason === undefined ? cached : undefined;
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
    live,
    workspace: () => workspace,
    engineState,
    dispose,
  };
}
