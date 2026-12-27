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
