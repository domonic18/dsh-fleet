import { request as httpRequest } from "node:http";

export interface RawResult {
  status: number;
  text: string;
}

export function raw(base: URL, method: string, path: string, headers: Record<string, string> = {}, body?: string): Promise<RawResult> {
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

export function post(base: URL, path: string, body: unknown, contentType = "application/json"): Promise<RawResult> {
  return raw(base, "POST", path, { "content-type": contentType }, JSON.stringify(body));
}

export function json(text: string): Record<string, unknown> {
  return JSON.parse(text) as Record<string, unknown>;
}

const DATA_PREFIX = "data: ".length;

export class SseReader {
  private readonly frames: Record<string, unknown>[] = [];
  private buffer = "";
  private readonly decoder = new TextDecoder();

  private constructor(private readonly reader: ReadableStreamDefaultReader<Uint8Array>) {}

  static async open(base: URL, path: string, signal: AbortSignal): Promise<SseReader> {
    const response = await fetch(new URL(path, base), { signal });
    const reader = response.body?.getReader();
    if (reader === undefined) throw new Error("无响应体");
    return new SseReader(reader);
  }

  all(): Record<string, unknown>[] {
    return [...this.frames];
  }

  // 等到谓词命中；流提前结束则抛错
  async waitFor(predicate: (frame: Record<string, unknown>) => boolean): Promise<Record<string, unknown>> {
    const existing = this.frames.find(predicate);
    if (existing !== undefined) return existing;
    for (;;) {
      const frame = await this.nextFrame();
      if (frame === undefined) throw new Error("SSE 流提前结束");
      if (predicate(frame)) return frame;
    }
  }

  // 排空剩余帧直到服务端关流
  async waitEnd(): Promise<void> {
    while ((await this.nextFrame()) !== undefined) {
      /* 排空 */
    }
  }

  private async nextFrame(): Promise<Record<string, unknown> | undefined> {
    for (;;) {
      const index = this.buffer.indexOf("\n\n");
      if (index !== -1) {
        const block = this.buffer.slice(0, index);
        this.buffer = this.buffer.slice(index + 2);
        const line = block.split("\n").find((candidate) => candidate.startsWith("data: "));
        if (line === undefined) continue;
        const frame = json(line.slice(DATA_PREFIX));
        this.frames.push(frame);
        return frame;
      }
      const { done, value } = await this.reader.read();
      if (done === true) return undefined;
      this.buffer += this.decoder.decode(value, { stream: true });
    }
  }
}

export async function until(check: () => boolean, message = "条件未满足"): Promise<void> {
  const deadline = Date.now() + 2000;
  while (Date.now() < deadline) {
    if (check()) return;
    await new Promise((resolve) => setTimeout(resolve, 20));
  }
  throw new Error(`等待超时：${message}`);
}
