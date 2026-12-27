import { randomUUID } from "node:crypto";
import { decodeFrame, encodeFrame, MuxProtocolError } from "./mux-protocol.js";
import { DshRpcError } from "./envelope.js";
import type { MuxServerFrame } from "./types.js";

const OPEN_TIMEOUT_MS = 10_000;

interface StreamState {
  queue: unknown[];
  done: boolean;
  error: unknown;
  notify: (() => void) | undefined;
}

export class MuxTransport {
  readonly #url: string;
  readonly #cookie: string;
  readonly #onDead: (reason: string) => void;
  #ws: WebSocket | undefined;
  #streams = new Map<string, StreamState>();

  constructor(url: string, cookie: string, onDead: (reason: string) => void) {
    this.#url = url;
    this.#cookie = cookie;
    this.#onDead = onDead;
  }

  get isOpen(): boolean {
    return this.#ws?.readyState === WebSocket.OPEN;
  }

  open(): Promise<void> {
    if (this.isOpen) return Promise.resolve();
    return new Promise((resolve, reject) => {
      const ws = new WebSocket(this.#url, { headers: { cookie: this.#cookie } });
      const timer = setTimeout(() => {
        ws.close();
        reject(new DshRpcError("client/ws-timeout", `${OPEN_TIMEOUT_MS}ms 内未完成 WS 升级`, this.#url));
      }, OPEN_TIMEOUT_MS);
      ws.onopen = () => {
        clearTimeout(timer);
        this.#ws = ws;
        resolve();
      };
      ws.onerror = () => {
        clearTimeout(timer);
        reject(new DshRpcError("client/ws-failed", "WS 升级失败（鉴权或网关拒绝）", this.#url));
      };
      ws.onclose = (event) => this.#die(`WS 连接关闭（code ${event.code}）`);
      ws.onmessage = (event) => this.#route(event.data);
    });
  }

  async *stream(endpoint: string, args: unknown): AsyncGenerator<unknown> {
    if (!this.isOpen) throw new DshRpcError("client/carrier-lost", "WS 载体未就绪或已断开", endpoint);
    const streamId = randomUUID();
    const state: StreamState = { queue: [], done: false, error: undefined, notify: undefined };
    this.#streams.set(streamId, state);
    this.#ws?.send(encodeFrame({ type: "open", streamId, endpoint, payload: { args } }));
    try {
      while (true) {
        if (state.queue.length > 0) yield state.queue.shift();
        else if (state.done) {
          if (state.error !== undefined) throw state.error;
          return;
        } else {
          await new Promise<void>((resolve) => {
            state.notify = resolve;
          });
        }
      }
    } finally {
      this.#streams.delete(streamId);
      if (this.isOpen && !state.done) {
        this.#ws?.send(encodeFrame({ type: "cancel", streamId }));
      }
    }
  }

  close(): void {
    if (this.#ws !== undefined && this.#ws.readyState < WebSocket.CLOSING) this.#ws.close();
    this.#failAll(new DshRpcError("client/closed", "客户端已关闭", undefined));
  }

  #route(data: string | Buffer): void {
    if (typeof data !== "string") data = data.toString("utf8");
    let frame: MuxServerFrame;
    try {
      frame = decodeFrame(data);
    } catch (error) {
      this.#die(error instanceof MuxProtocolError ? error.message : "帧解析失败");
      return;
    }
    const state = this.#streams.get(frame.streamId);
    if (state === undefined) return;
    if (frame.type === "item") {
      state.queue.push(frame.value);
    } else if (frame.type === "error") {
      state.done = true;
      state.error = new DshRpcError(frame.error.code, frame.error.message, frame.error.details);
    } else {
      state.done = true;
    }
    state.notify?.();
    state.notify = undefined;
  }

  #die(reason: string): void {
    this.#ws = undefined;
    this.#failAll(new DshRpcError("client/carrier-lost", reason, undefined));
    this.#onDead(reason);
  }

  #failAll(error: DshRpcError): void {
    for (const state of this.#streams.values()) {
      state.done = true;
      state.error ??= error;
      state.notify?.();
      state.notify = undefined;
    }
  }
}
