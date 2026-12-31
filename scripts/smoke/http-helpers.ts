// fleet-smoke 的 HTTP / SSE / 断言公共件（拆出来控制主脚本体积）
import { request as httpRequest } from "node:http";
import type { TimelineItem } from "../../server/src/agents/timeline.js";

const TURN_TIMEOUT_MS = 10_000;

type Frame = Record<string, unknown>;

export function assert(condition: unknown, message: string): asserts condition {
  if (!condition) throw new Error(`断言失败：${message}`);
  console.log(`ok    ${message}`);
}

export function raw(base: URL, method: string, path: string, headers: Record<string, string> = {}, body?: string): Promise<{ status: number; text: string }> {
  return new Promise((resolve, reject) => {
    const request = httpRequest({ hostname: "127.0.0.1", port: base.port, method, path, headers }, (response) => {
      let text = "";
      response.setEncoding("utf8");
      response.on("data", (chunk: string) => {
        text += chunk;
      });
      response.on("end", () => {
        resolve({ status: response.statusCode ?? 0, text });
      });
    });
    request.on("error", reject);
    request.end(body);
  });
}

export function post(base: URL, path: string, body: unknown, contentType = "application/json"): Promise<{ status: number; text: string }> {
  return raw(base, "POST", path, { "content-type": contentType }, JSON.stringify(body));
}

export function json(text: string): Record<string, unknown> {
  return JSON.parse(text) as Record<string, unknown>;
}

export function label(frame: Frame): string {
  if (frame.kind === "event") {
    const event = frame.event as Record<string, unknown>;
    const parts = ["event", String(event.type)];
    for (const key of ["itemId", "kind", "status"]) {
      if (typeof event[key] === "string") parts.push(event[key]);
    }
    return parts.join(":");
  }
  if (frame.kind === "delta") return `delta:${String(frame.itemId)}`;
  if (frame.kind === "status") return `status:${String((frame.conversation as { status: string }).status)}`;
  if (frame.kind === "notice") return `notice:${String(frame.text)}`;
  return String(frame.kind);
}

// 期望标签按相对顺序出现（允许中间夹无关帧，如 meta 引发的 status）
export function assertInOrder(labels: string[], expected: string[], message: string): void {
  let cursor = 0;
  for (const entry of labels) {
    if (entry === expected[cursor]) cursor += 1;
    if (cursor === expected.length) break;
  }
  assert(cursor === expected.length, message);
}

export class SseClient {
  private readonly frames: Frame[] = [];
  private buffer = "";
  private readonly decoder = new TextDecoder();
  private readonly controller = new AbortController();
  private reader: ReadableStreamDefaultReader<Uint8Array> | undefined;

  private constructor(private readonly url: URL) {}

  static async open(base: URL, conversationId: string): Promise<SseClient> {
    const client = new SseClient(new URL(`/api/agents/events?conversationId=${encodeURIComponent(conversationId)}`, base));
    const response = await fetch(client.url, { signal: client.controller.signal });
    const reader = response.body?.getReader();
    if (reader === undefined) throw new Error("SSE 无响应体");
    client.reader = reader;
    return client;
  }

  labels(): string[] {
    return this.frames.map((frame) => label(frame));
  }

  stop(): void {
    this.controller.abort();
  }

  async waitFor(predicate: (frame: Frame) => boolean, message: string): Promise<Frame> {
    const existing = this.frames.find(predicate);
    if (existing !== undefined) return existing;
    const reader = this.reader;
    if (reader === undefined) throw new Error("SSE 未连接");
    const timer = setTimeout(() => this.controller.abort(), TURN_TIMEOUT_MS);
    try {
      for (;;) {
        const { done, value } = await reader.read();
        if (done === true) throw new Error(`SSE 流提前结束：${message}`);
        this.buffer += this.decoder.decode(value, { stream: true });
        for (;;) {
          const index = this.buffer.indexOf("\n\n");
          if (index === -1) break;
          const block = this.buffer.slice(0, index);
          this.buffer = this.buffer.slice(index + 2);
          const line = block.split("\n").find((candidate) => candidate.startsWith("data: "));
          if (line === undefined) continue;
          const frame = json(line.slice("data: ".length));
          this.frames.push(frame);
          if (predicate(frame)) return frame;
        }
      }
    } catch (error) {
      if (this.controller.signal.aborted && !String(error).includes("提前结束")) {
        throw new Error(`等待 SSE 帧超时：${message}`, { cause: error });
      }
      throw error;
    } finally {
      clearTimeout(timer);
    }
  }
}

export function timelineItems(snapshot: Record<string, unknown>): TimelineItem[] {
  const timeline = snapshot.timeline as { entries: { type: string; item?: TimelineItem }[] };
  return timeline.entries.filter((entry) => entry.type === "item").map((entry) => entry.item as TimelineItem);
}
