import type { ServerResponse } from "node:http";
import type { AgentsManager } from "../agents/manager.js";
import type { BroadcastPayload } from "../agents/types.js";
import type { ConversationSnapshot } from "../agents/timeline.js";
import { HttpError } from "./errors.js";
import { openFeedStream } from "./sse.js";

// /api/agents/events：订阅先入缓冲再取快照，event-log 同一条链先落库后广播，快照已含的事件按 seq 过滤；delta 不落库，全部回放
export function handleAgentsEvents(response: ServerResponse, manager: AgentsManager, conversationId: string): void {
  if (conversationId.length === 0) {
    throw new HttpError(400, "缺少参数：conversationId");
  }
  openFeedStream<BroadcastPayload, ConversationSnapshot>(response, {
    subscribe: (onPayload) => manager.subscribe(conversationId, onPayload),
    snapshot: () => {
      const snapshot = manager.snapshot(conversationId);
      if (snapshot === undefined) throw new HttpError(404, "对话不存在");
      return snapshot;
    },
    sendSnapshot: (sse, snapshot) => sse.send({ kind: "snapshot", ...snapshot }),
    included: (snapshot, payload) =>
      (payload.kind === "event" && payload.seq <= snapshot.lastSeq) ||
      (payload.kind === "status" && payload.conversation.updatedAt <= snapshot.conversation.updatedAt),
  });
}
