import { projectEvents } from "./conversation.js";
import type { AgentsStore } from "./types.js";

function isPendingRequest(item: { kind: string; status: string }): boolean {
  return item.status === "pending" && (item.kind === "approval" || item.kind === "question");
}

// 每对话待应答的审批/提问数，供侧栏「待确认」过滤：只有 running 的对话可能挂 pending（回合收尾即收敛成 cancelled），
// 投影语义同 snapshot（keepPendingRequests = true）
export function collectPendingRequests(store: AgentsStore): Record<string, number> {
  const counts: Record<string, number> = {};
  for (const conversation of store.listConversations()) {
    if (conversation.status !== "running") continue;
    const events = store.listEvents(conversation.id).map((record) => record.event);
    let pending = 0;
    for (const entry of projectEvents(events, true).entries) {
      if (entry.type === "item" && isPendingRequest(entry.item)) pending += 1;
    }
    if (pending > 0) counts[conversation.id] = pending;
  }
  return counts;
}
