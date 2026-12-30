import type { ServerResponse } from "node:http";

const HEARTBEAT_MS = 15_000;

export interface SseStream {
  send(frame: unknown): void;
  close(): void;
  onClose(callback: () => void): void;
}

export function openSse(response: ServerResponse, options: { heartbeatMs?: number } = {}): SseStream {
  response.writeHead(200, {
    "content-type": "text/event-stream; charset=utf-8",
    "cache-control": "no-store",
    connection: "keep-alive",
  });
  response.flushHeaders();
  response.write(": connected\n\n");
  const timer = setInterval(() => {
    response.write(": ping\n\n");
  }, options.heartbeatMs ?? HEARTBEAT_MS);
  timer.unref();
  const closeCallbacks: (() => void)[] = [];
  let closed = false;
  const finish = (): void => {
    if (closed) {
      return;
    }
    closed = true;
    clearInterval(timer);
    for (const callback of closeCallbacks) {
      callback();
    }
  };
  response.on("close", finish);
  return {
    send(frame) {
      if (!closed) {
        response.write(`data: ${JSON.stringify(frame)}\n\n`);
      }
    },
    close() {
      finish();
      response.end();
    },
    onClose(callback) {
      if (closed) {
        callback();
      } else {
        closeCallbacks.push(callback);
      }
    },
  };
}

// 快照 + 回放 + 实时的 SSE 握手：先入缓冲再取快照（取快照期间到达的帧不丢），
// 快照发出后补发缓冲里快照之后的部分，再转实时；断连退订
export interface SseFeed<P, S> {
  subscribe(onPayload: (payload: P) => void): () => void;
  // 拿不到快照时直接抛 HttpError（先退订）
  snapshot(): S;
  sendSnapshot(sse: SseStream, snapshot: S): void;
  // 缓冲帧是否已在快照里（是则不再补发）
  included(snapshot: S, payload: P): boolean;
}

export function openFeedStream<P, S>(response: ServerResponse, feed: SseFeed<P, S>): void {
  const buffer: P[] = [];
  let live = false;
  let sse: SseStream | undefined;
  const unsubscribe = feed.subscribe((payload) => {
    if (live && sse !== undefined) sse.send(payload);
    else buffer.push(payload);
  });
  let snapshot: S;
  try {
    snapshot = feed.snapshot();
  } catch (error) {
    unsubscribe();
    throw error;
  }
  sse = openSse(response);
  feed.sendSnapshot(sse, snapshot);
  for (const payload of buffer) {
    if (!feed.included(snapshot, payload)) sse.send(payload);
  }
  live = true;
  sse.onClose(() => {
    sse = undefined;
    unsubscribe();
  });
}

// 逐帧泵送一条可迭代的 follow 流：流结束或出错都先关 SSE（出错先发一条 failure 提示帧），finally 一律 onEnd
export interface FollowFeed<T> {
  frames: AsyncIterable<T>;
  toFrame(value: T): unknown;
  failure(error: unknown): unknown;
  onEnd(): void;
}

export function pumpFollow<T>(sse: SseStream, feed: FollowFeed<T>): void {
  void (async () => {
    try {
      for await (const value of feed.frames) sse.send(feed.toFrame(value));
      sse.close();
    } catch (error) {
      sse.send(feed.failure(error));
      sse.close();
    } finally {
      feed.onEnd();
    }
  })();
}

// 先开 SSE 再去连引擎：引擎冷启动最长几十秒，浏览器要先拿到响应头与心跳。连接失败发一条 failure 帧后关流；
// 等引擎期间浏览器若已断开，连接一到就释放，不把 follow 连接挂在那儿
export interface FollowSource<T> {
  open(): Promise<{ frames: AsyncIterable<T>; release(): void }>;
  toFrame(value: T): unknown;
  failure(error: unknown): unknown;
}

export async function openFollowStream<T>(response: ServerResponse, source: FollowSource<T>): Promise<void> {
  const sse = openSse(response);
  let closed = false;
  // 浏览器断开与流结束都会走到释放，连接只放一次
  const held: { release: (() => void) | undefined } = { release: undefined };
  const release = (): void => {
    const fn = held.release;
    held.release = undefined;
    fn?.();
  };
  sse.onClose(() => {
    closed = true;
    release();
  });
  let opened: { frames: AsyncIterable<T>; release(): void };
  try {
    opened = await source.open();
  } catch (error) {
    sse.send(source.failure(error));
    sse.close();
    return;
  }
  held.release = opened.release;
  if (closed) {
    release();
    return;
  }
  pumpFollow(sse, { frames: opened.frames, toFrame: source.toFrame, failure: source.failure, onEnd: release });
}

// 引擎 follow 流失效的提示帧文案（DSH 会话流与 MCP 流共用）
export function streamBroken(error: unknown): Record<string, unknown> {
  return { kind: "notice", text: `引擎流中断：${error instanceof Error ? error.message : String(error)}` };
}
