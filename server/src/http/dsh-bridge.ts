import type { DshClient, SessionRef } from "../dsh-client/client.js";
import type { EngineState } from "../engine/engine.js";
import type { EngineInfo, EngineInfoProbe } from "../engine/info.js";
import { createDshConnection } from "./dsh-connection.js";
import type { DshEndpoint, EngineLike } from "./dsh-connection.js";
import { createSessionDirectory } from "./dsh-sessions.js";
import type { SessionsResult } from "./dsh-sessions.js";

export type { DshEndpoint, EngineLike } from "./dsh-connection.js";

export type { SessionSummary, SessionsResult } from "./dsh-sessions.js";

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
  // 建会话并登记进注册表（引擎列表里暂时没有的会话靠它补齐）
  createSession(cwd?: string): Promise<SessionRef>;
  renameSession(sessionId: string, title: string): Promise<string>;
  archiveSession(sessionId: string): Promise<void>;
  unarchiveSession(sessionId: string): Promise<void>;
  pinSession(sessionId: string, pinned: boolean): Promise<void>;
  dispose(): void;
}

// 组合根：端点生命周期（dsh-connection）+ 会话目录（dsh-sessions）
export function createDshBridge(options: DshBridgeOptions = {}): DshBridge {
  const { engineInfo } = options;
  const connection = createDshConnection(options);
  const directory = createSessionDirectory(() => connection.workspace());

  async function withClient<T>(run: (live: DshClient) => Promise<T>): Promise<T> {
    return run(await connection.client());
  }

  // state 永不降级：有活 client 走引擎路径（失败回注册表），没有也不触发连接；引擎信息与启动状态无关，一并下发
  async function state(): Promise<DshState> {
    const info = engineInfo === undefined ? {} : { engineInfo: await engineInfo() };
    const engine = connection.engineState();
    const live = connection.live();
    if (live !== undefined) {
      try {
        return { engine, ...info, ...(await directory.list(live)) };
      } catch {
        /* 引擎路径失败，降级注册表 */
      }
    }
    return { engine, ...info, ...directory.registryResult() };
  }

  async function createSession(cwd?: string): Promise<SessionRef> {
    const ref = await (await connection.client()).createSession(cwd === undefined || cwd.length === 0 ? {} : { cwd });
    directory.register(ref);
    return ref;
  }

  return {
    client: connection.client,
    followClient: connection.followClient,
    engineState: connection.engineState,
    state,
    sessions: async () => directory.list(await connection.client()),
    createSession,
    renameSession: (sessionId, title) => withClient((live) => directory.rename(live, sessionId, title)),
    archiveSession: (sessionId) => withClient((live) => directory.archive(live, sessionId)),
    unarchiveSession: (sessionId) => withClient((live) => directory.unarchive(live, sessionId)),
    pinSession: (sessionId, pinned) => withClient((live) => directory.pin(live, sessionId, pinned)),
    dispose: connection.dispose,
  };
}
