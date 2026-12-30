import { randomUUID } from "node:crypto";
import { connectPeer } from "./connect.js";
import { decodeResponse, DshRpcError, encodeRequest } from "./envelope.js";
import { MuxTransport } from "./transport.js";
import type {
  EngineSessionItem,
  FollowValue,
  McpManagedServerView,
  McpProbeResult,
  ModelsCatalog,
  SettingsDescribeValue,
  SettingsNamespaceView,
  SettingsPathOp,
  SkillEntry,
  WorkspaceFrame,
} from "./types.js";

export type { FollowValue } from "./types.js";

// 引擎半死（TCP 通、不回包）时请求不能无限挂着；连接测试要拉起 MCP 服务器，等得久一些
const CALL_TIMEOUT_MS = 30_000;
const PROBE_TIMEOUT_MS = 60_000;

export interface CallOptions {
  timeoutMs?: number;
}

export interface SessionRef {
  sessionId: string;
  cwd?: string;
}

export interface ModelSelection {
  provider: string;
  model: string;
  reasoningEffort?: string;
}

function stringArray(value: unknown): string[] {
  return Array.isArray(value) ? value.filter((item): item is string => typeof item === "string") : [];
}

export class DshClient {
  static async connect(port: number, token: string): Promise<DshClient> {
    const cookie = await connectPeer(port, token);
    const client = new DshClient(port, cookie);
    await client.#transport.open();
    return client;
  }

  readonly #port: number;
  readonly #cookie: string;
  readonly #transport: MuxTransport;
  #dead: string | undefined;

  private constructor(port: number, cookie: string) {
    this.#port = port;
    this.#cookie = cookie;
    this.#transport = new MuxTransport(`ws://127.0.0.1:${port}/api/remote.mux`, cookie, (reason) => {
      this.#dead ??= reason;
    });
  }

  get deadReason(): string | undefined {
    return this.#dead;
  }

  async call(method: string, args: unknown = {}, options: CallOptions = {}): Promise<unknown> {
    this.#assertAlive();
    const timeoutMs = options.timeoutMs ?? CALL_TIMEOUT_MS;
    const signal = AbortSignal.timeout(timeoutMs);
    let response: Response;
    try {
      response = await fetch(`http://127.0.0.1:${this.#port}/api/${method}`, {
        method: "POST",
        headers: { "content-type": "application/json", cookie: this.#cookie },
        body: JSON.stringify(encodeRequest(method, args)),
        signal,
      });
    } catch (error) {
      if (signal.aborted) throw new DshRpcError("client/timeout", `${method} 在 ${String(timeoutMs)}ms 内没有响应`, undefined);
      throw error;
    }
    if (response.status === 401) {
      this.#dead ??= "cookie 已失效（401）";
      throw new DshRpcError("client/unauthorized", "引擎连接已失效，需重建 DshClient", method);
    }
    if (!response.ok) {
      throw new DshRpcError("client/http-error", `${method} 返回 HTTP ${response.status}`, await response.text());
    }
    return (await decodeResponse(await response.text())).value;
  }

  async createSession(options: { cwd?: string } = {}): Promise<SessionRef> {
    const value = (await this.call("session/create", { request: options })) as Partial<SessionRef>;
    if (typeof value.sessionId !== "string" || value.sessionId.length === 0) {
      throw new DshRpcError("client/bad-response", "session/create 未返回 sessionId", value);
    }
    return value.cwd === undefined ? { sessionId: value.sessionId } : { sessionId: value.sessionId, cwd: value.cwd };
  }

  async prompt(sessionId: string, text: string): Promise<void> {
    await this.call("session/prompt", {
      request: { requestId: randomUUID(), sessionId, mode: "queue", content: [{ type: "text", text }] },
    });
  }

  async selectModel(sessionId: string, selection: ModelSelection): Promise<ModelSelection> {
    const value = (await this.call("session/selectModel", { request: { sessionId, ...selection } })) as {
      selected: ModelSelection;
    };
    return value.selected;
  }

  async cancel(sessionId: string): Promise<void> {
    await this.call("session/cancel", { request: { sessionId } });
  }

  async permissionCatalog(): Promise<unknown> {
    return this.call("permissionPresets/catalog", {});
  }

  async setPermission(sessionId: string, preset: string): Promise<string> {
    const value = (await this.call("permissionPresets/set", { request: { sessionId, preset } })) as { currentValue?: unknown };
    return typeof value?.currentValue === "string" ? value.currentValue : preset;
  }

  // 队列撤回：宿主按 itemId 从 inbox splice 掉一条（同一 SSE 会推 agent/inbox/spliced）
  async removeQueued(sessionId: string, itemId: string): Promise<void> {
    await this.call("session/updateQueue", { request: { sessionId, itemId, action: { kind: "remove" } } });
  }

  follow(sessionId: string): AsyncGenerator<FollowValue, void, undefined> {
    return this.#transport.stream("session/follow", {
      request: { address: { kind: "session", sessionId }, assistantStream: true },
    }) as AsyncGenerator<FollowValue, void, undefined>;
  }

  async modelsCatalog(): Promise<ModelsCatalog> {
    return (await this.call("models/catalog")) as ModelsCatalog;
  }

  // 宿主 0.3.0-rc.4 实证：session/list 的参数包在 _request 下、返回 { items }（形状不符视为失败，调用方回退注册表）；
  // 其余 session/* 与 workspace/* 都是 { request }，models/catalog 不包
  async listSessions(): Promise<EngineSessionItem[]> {
    const value = (await this.call("session/list", { _request: {} })) as { items?: unknown };
    if (value === null || typeof value !== "object" || !Array.isArray(value.items)) {
      throw new DshRpcError("client/bad-response", "session/list 未返回 items 数组", value);
    }
    const items: EngineSessionItem[] = [];
    for (const item of value.items) {
      if (item === null || typeof item !== "object") continue;
      const session = item as EngineSessionItem;
      if (typeof session.sessionId === "string" && session.sessionId.length > 0) items.push(session);
    }
    return items;
  }

  async renameSession(sessionId: string, title: string): Promise<string> {
    const value = (await this.call("session/rename", { request: { sessionId, title } })) as { title?: unknown };
    return typeof value?.title === "string" ? value.title : title;
  }

  // 归档/置顶类响应都是变更后的全量集合；宿主对重复归档/取消归档幂等
  async archiveSession(sessionId: string): Promise<string[]> {
    const value = (await this.call("workspace/archiveSession", { request: { sessionId } })) as { archivedSessionIds?: unknown };
    return stringArray(value?.archivedSessionIds);
  }

  async unarchiveSession(sessionId: string): Promise<string[]> {
    const value = (await this.call("workspace/unarchiveSession", { request: { sessionId } })) as { archivedSessionIds?: unknown };
    return stringArray(value?.archivedSessionIds);
  }

  async pinSession(sessionId: string, pinned: boolean): Promise<string[]> {
    const value = (await this.call(pinned ? "workspace/pinSession" : "workspace/unpinSession", {
      request: { sessionId },
    })) as { pinnedSessionIds?: unknown };
    return stringArray(value?.pinnedSessionIds);
  }

  followWorkspace(): AsyncGenerator<WorkspaceFrame, void, undefined> {
    return this.#transport.stream("workspace/follow", {}) as AsyncGenerator<WorkspaceFrame, void, undefined>;
  }

  async listSkills(sessionId: string): Promise<SkillEntry[]> {
    const value = (await this.call("skills/list", { request: { sessionId } })) as { skills?: unknown };
    if (value === null || typeof value !== "object" || !Array.isArray(value.skills)) {
      throw new DshRpcError("client/bad-response", "skills/list 未返回 skills 数组", value);
    }
    return value.skills.filter(
      (item): item is SkillEntry =>
        item !== null && typeof item === "object" && typeof (item as SkillEntry).name === "string",
    );
  }

  async settingsDescribe(): Promise<SettingsDescribeValue> {
    const value = (await this.call("settings/describe", {})) as Partial<SettingsDescribeValue>;
    if (value === null || typeof value !== "object" || !Array.isArray(value.namespaces)) {
      throw new DshRpcError("client/bad-response", "settings/describe 未返回 namespaces 数组", value);
    }
    return { writable: value.writable !== false, hasDocument: value.hasDocument === true, namespaces: value.namespaces };
  }

  async settingsMutate(ns: string, ops: SettingsPathOp[], expectedRevision?: number): Promise<SettingsNamespaceView> {
    const args: Record<string, unknown> = { ns, ops };
    if (expectedRevision !== undefined) args.expectedRevision = expectedRevision;
    return (await this.call("settings/mutate", args)) as SettingsNamespaceView;
  }

  watchMcpServers(): AsyncGenerator<McpManagedServerView[], void, undefined> {
    return this.#transport.stream("mcpManager/watch", {}) as AsyncGenerator<McpManagedServerView[], void, undefined>;
  }

  async probeMcpServer(name: string): Promise<McpProbeResult> {
    return (await this.call("mcpManager/probe", { name }, { timeoutMs: PROBE_TIMEOUT_MS })) as McpProbeResult;
  }

  async restartMcpServer(name: string): Promise<void> {
    await this.call("mcpManager/restart", { name });
  }

  close(): void {
    this.#transport.close();
  }

  #assertAlive(): void {
    if (this.#dead !== undefined) {
      throw new DshRpcError("client/carrier-lost", `连接已失效：${this.#dead}`, undefined);
    }
  }
}
