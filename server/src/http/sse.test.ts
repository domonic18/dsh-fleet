import { createServer } from "node:http";
import { describe, expect, it } from "vitest";
import { openSse } from "./sse.js";

function startSse(heartbeatMs: number, onClosed: () => void) {
  const server = createServer((request, response) => {
    const sse = openSse(response, { heartbeatMs });
    sse.send({ kind: "first", value: 1 });
    setTimeout(() => sse.send({ kind: "second", value: 2 }), 30);
    sse.onClose(onClosed);
  });
  return new Promise<{ server: ReturnType<typeof createServer>; base: URL }>((resolve, reject) => {
    server.once("error", reject);
    server.listen(0, "127.0.0.1", () => {
      const address = server.address();
      if (address === null || typeof address === "string") {
        reject(new Error("无端口"));
        return;
      }
      resolve({ server, base: new URL(`http://127.0.0.1:${address.port}`) });
    });
  });
}

async function readUntil(base: URL, abort: AbortController, needle: string): Promise<string> {
  const response = await fetch(new URL("/events", base), { signal: abort.signal });
  const reader = response.body?.getReader();
  if (reader === undefined) throw new Error("无响应体");
  const decoder = new TextDecoder();
  let text = "";
  while (!text.includes(needle)) {
    const { done, value } = await reader.read();
    if (done === true) break;
    text += decoder.decode(value, { stream: true });
  }
  return text;
}

describe("openSse", () => {
  it("writes data frames and heartbeat comments, cleans up on client disconnect", async () => {
    let closed = false;
    const { server, base } = await startSse(40, () => {
      closed = true;
    });
    const abort = new AbortController();
    const text = await readUntil(base, abort, ": ping");
    expect(text.startsWith(": connected\n\n")).toBe(true);
    expect(text).toContain('data: {"kind":"first","value":1}\n\n');
    expect(text).toContain('data: {"kind":"second","value":2}\n\n');
    abort.abort();
    await new Promise((resolve) => setTimeout(resolve, 100));
    expect(closed).toBe(true);
    await new Promise((resolve) => server.close(() => resolve(null)));
  });

  it("ends the response stream on close", async () => {
    const server = createServer((request, response) => {
      const sse = openSse(response, { heartbeatMs: 10_000 });
      sse.send({ kind: "only" });
      sse.close();
    });
    const base = await new Promise<URL>((resolve, reject) => {
      server.once("error", reject);
      server.listen(0, "127.0.0.1", () => {
        const address = server.address();
        if (address === null || typeof address === "string") {
          reject(new Error("无端口"));
          return;
        }
        resolve(new URL(`http://127.0.0.1:${address.port}`));
      });
    });
    const response = await fetch(new URL("/events", base));
    const text = await response.text();
    expect(text).toContain('data: {"kind":"only"}\n\n');
    expect(response.headers.get("content-type")).toBe("text/event-stream; charset=utf-8");
    await new Promise((resolve) => server.close(() => resolve(null)));
  });
});
