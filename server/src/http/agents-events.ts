import type { ServerResponse } from "node:http";
import type { AgentsManager } from "../agents/manager.js";
import type { BroadcastPayload } from "../agents/types.js";
import { HttpError } from "./errors.js";
import { openSse } from "./sse.js";
import type { SseStream } from "./sse.js";

// 订阅先入缓冲再取快照：event-log 同一条链先落库后广播，快照已含的事件按 seq 过滤；delta 不落库，全部回放
export function handleAgentsEvents(response: ServerResponse, manager: AgentsManager, conversationId: string): void {
  if (conversationId.length === 0) {
    throw new HttpError(400, "缺少参数：conversationId");
  }
  const buffer: BroadcastPayload[] = [];
  let live = false;
  let sse: SseStream | undefined;
  const unsubscribe = manager.subscribe(conversationId, (payload) => {
    if (live && sse !== undefined) {
      sse.send(payload);
    } else {
      buffer.push(payload);
    }
  });
  const snapshot = manager.snapshot(conversationId);
  if (snapshot === undefined) {
    unsubscribe();
    throw new HttpError(404, "对话不存在");
  }
  sse = openSse(response);
  sse.send({ kind: "snapshot", ...snapshot });
  for (const payload of buffer) {
    if (payload.kind === "event" && payload.seq <= snapshot.lastSeq) {
      continue;
    }
    if (payload.kind === "status" && payload.conversation.updatedAt <= snapshot.conversation.updatedAt) {
      continue;
    }
    sse.send(payload);
  }
  live = true;
  sse.onClose(() => {
    sse = undefined;
    unsubscribe();
  });
}
