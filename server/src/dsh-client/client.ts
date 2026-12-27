import { randomUUID } from "node:crypto";
import { connectPeer } from "./connect.js";
import { decodeResponse, DshRpcError, encodeRequest } from "./envelope.js";
import { MuxTransport } from "./transport.js";
import type { FollowValue, ModelsCatalog } from "./types.js";

export type { FollowValue } from "./types.js";

export interface SessionRef {
  sessionId: string;
  cwd?: string;
}

export interface ModelSelection {
  provider: string;
  model: string;
  reasoningEffort?: string;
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

  async call(method: string, args: unknown = {}): Promise<unknown> {
    this.#assertAlive();
    const response = await fetch(`http://127.0.0.1:${this.#port}/api/${method}`, {
      method: "POST",
      headers: { "content-type": "application/json", cookie: this.#cookie },
      body: JSON.stringify(encodeRequest(method, args)),
    });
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

  follow(sessionId: string): AsyncGenerator<FollowValue, void, undefined> {
    return this.#transport.stream("session/follow", {
      request: { address: { kind: "session", sessionId }, assistantStream: true },
    }) as AsyncGenerator<FollowValue, void, undefined>;
  }

  async modelsCatalog(): Promise<ModelsCatalog> {
    return (await this.call("models/catalog")) as ModelsCatalog;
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
