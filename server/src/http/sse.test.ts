import { createServer } from "node:http";
import type { IncomingMessage, Server, ServerResponse } from "node:http";
import { describe, expect, it } from "vitest";
import { HttpError } from "./errors.js";
import { openFeedStream, openFollowStream, openSse, pumpFollow, streamBroken } from "./sse.js";
import { waitUntil } from "../testing/wait-until.js";

function listen(handler: (request: IncomingMessage, response: ServerResponse) => void): Promise<{ server: Server; base: URL }> {
  const server = createServer(handler);
  return new Promise((resolve, reject) => {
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

function close(server: Server): Promise<unknown> {
  return new Promise((resolve) => server.close(() => resolve(null)));
}

const until = async (check: () => boolean): Promise<void> => {
  for (let i = 0; i < 100 && !check(); i++) await new Promise((resolve) => setTimeout(resolve, 10));
};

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
    await waitUntil(() => closed);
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

describe("openFeedStream", () => {
  it("先发快照，再补发缓冲里快照未含的帧，之后转实时；断连退订", async () => {
    let emit: (payload: { seq: number }) => void = () => {};
    let unsubscribed = 0;
    const { server, base } = await listen((request, response) => {
      openFeedStream<{ seq: number }, { last: number }>(response, {
        subscribe: (onPayload) => {
          emit = (payload) => onPayload(payload);
          // 取快照期间到达的两帧：seq 5 快照已含、seq 6 需要补发
          emit({ seq: 5 });
          emit({ seq: 6 });
          return () => {
            unsubscribed += 1;
          };
        },
        snapshot: () => ({ last: 5 }),
        sendSnapshot: (sse, snapshot) => sse.send({ kind: "snapshot", last: snapshot.last }),
        included: (snapshot, payload) => payload.seq <= snapshot.last,
      });
      emit({ seq: 7 });
    });
    const abort = new AbortController();
    const text = await readUntil(base, abort, '"seq":7');
    const at = (needle: string): number => text.indexOf(needle);
    expect(at('{"kind":"snapshot","last":5}')).toBeGreaterThan(-1);
    expect(at('{"seq":6}')).toBeGreaterThan(at('{"kind":"snapshot","last":5}'));
    expect(at('{"seq":7}')).toBeGreaterThan(at('{"seq":6}'));
    expect(text).not.toContain('{"seq":5}');
    abort.abort();
    await until(() => unsubscribed === 1);
    expect(unsubscribed).toBe(1);
    await close(server);
  });

  it("快照拿不到时先退订再抛错，不写响应头", async () => {
    let unsubscribed = 0;
    const { server, base } = await listen((request, response) => {
      try {
        openFeedStream<{ seq: number }, { last: number }>(response, {
          subscribe: () => () => {
            unsubscribed += 1;
          },
          snapshot: () => {
            throw new HttpError(404, "对话不存在");
          },
          sendSnapshot: () => {},
          included: () => false,
        });
      } catch (error) {
        if (error instanceof HttpError) {
          response.writeHead(error.status, { "content-type": "application/json" });
          response.end(JSON.stringify({ ok: false, error: error.message }));
        }
      }
    });
    const response = await fetch(base);
    expect(response.status).toBe(404);
    expect(await response.json()).toEqual({ ok: false, error: "对话不存在" });
    expect(unsubscribed).toBe(1);
    await close(server);
  });
});

describe("pumpFollow", () => {
  it("逐帧送 SSE，流结束后关流并执行 onEnd", async () => {
    let ended = 0;
    const { server, base } = await listen((request, response) => {
      const sse = openSse(response, { heartbeatMs: 10_000 });
      async function* frames(): AsyncGenerator<{ n: number }> {
        yield { n: 1 };
        yield { n: 2 };
      }
      pumpFollow(sse, {
        frames: frames(),
        toFrame: (value) => ({ kind: "frame", ...value }),
        failure: streamBroken,
        onEnd: () => {
          ended += 1;
        },
      });
    });
    const text = await (await fetch(base)).text();
    expect(text).toContain('data: {"kind":"frame","n":1}\n\n');
    expect(text).toContain('data: {"kind":"frame","n":2}\n\n');
    expect(ended).toBe(1);
    await close(server);
  });

  it("流失效发一条 notice 提示帧后关流，onEnd 照常执行", async () => {
    let ended = 0;
    const { server, base } = await listen((request, response) => {
      const sse = openSse(response, { heartbeatMs: 10_000 });
      const frames: AsyncIterable<never> = {
        [Symbol.asyncIterator]: () => ({ next: () => Promise.reject(new Error("引擎断了")) }),
      };
      pumpFollow(sse, {
        frames,
        toFrame: (value) => value,
        failure: streamBroken,
        onEnd: () => {
          ended += 1;
        },
      });
    });
    const text = await (await fetch(base)).text();
    expect(text).toContain('data: {"kind":"notice","text":"引擎流中断：引擎断了"}\n\n');
    expect(ended).toBe(1);
    await close(server);
  });
});

describe("openFollowStream", () => {
  it("响应头先到，连接到手后逐帧送，流结束释放连接", async () => {
    let released = 0;
    let connected = false;
    const { server, base } = await listen((request, response) => {
      void openFollowStream<{ n: number }>(response, {
        open: async () => {
          await new Promise((resolve) => setTimeout(resolve, 120));
          connected = true;
          return {
            frames: (async function* () {
              yield { n: 1 };
            })(),
            release: () => {
              released += 1;
            },
          };
        },
        toFrame: (value) => ({ kind: "frame", ...value }),
        failure: streamBroken,
      });
    });
    const response = await fetch(base);
    expect(response.headers.get("content-type")).toBe("text/event-stream; charset=utf-8");
    expect(connected).toBe(false);
    const text = await response.text();
    expect(text.startsWith(": connected\n\n")).toBe(true);
    expect(text).toContain('data: {"kind":"frame","n":1}\n\n');
    expect(connected).toBe(true);
    expect(released).toBe(1);
    await close(server);
  });

  it("连接失败：发一条 notice 提示帧后关流", async () => {
    const { server, base } = await listen((request, response) => {
      void openFollowStream<never>(response, {
        open: () => Promise.reject(new Error("dsh 引擎不可用")),
        toFrame: () => ({}),
        failure: streamBroken,
      });
    });
    const text = await (await fetch(base)).text();
    expect(text).toContain('data: {"kind":"notice","text":"引擎流中断：dsh 引擎不可用"}');
    await close(server);
  });

  it("等引擎期间浏览器断开：连接一到就释放，不泵帧", async () => {
    let released = 0;
    let started = 0;
    let open: () => void = () => {};
    const gate = new Promise<void>((resolve) => {
      open = resolve;
    });
    const { server, base } = await listen((request, response) => {
      void openFollowStream<{ n: number }>(response, {
        open: async () => {
          await gate;
          return {
            frames: (async function* () {
              started += 1;
              yield { n: 1 };
            })(),
            release: () => {
              released += 1;
            },
          };
        },
        toFrame: (value) => value,
        failure: streamBroken,
      });
    });
    const abort = new AbortController();
    await fetch(base, { signal: abort.signal });
    abort.abort();
    await new Promise((resolve) => setTimeout(resolve, 80));
    open();
    await until(() => released === 1);
    expect(released).toBe(1);
    expect(started).toBe(0);
    await close(server);
  });
});
