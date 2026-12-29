import type { ConversationRecord, TranscriptRecord } from "./types.js";

export interface TimelineItem {
  itemId: string;
  kind: string;
  status: string;
  finished?: boolean;
  [key: string]: unknown;
}

export type TimelineEntry = { type: "user"; text: string } | { type: "item"; item: TimelineItem };

export interface TimelineProjection {
  entries: TimelineEntry[];
  turn: string;
}

export interface ConversationSnapshot {
  conversation: ConversationRecord;
  events: TranscriptRecord[];
  timeline: TimelineProjection;
  lastSeq: number;
}

const META_KEYS = [
  "text",
  "title",
  "detail",
  "toolName",
  "input",
  "diff",
  "requestId",
  "options",
  "questions",
  "status",
  "output",
  "decision",
  "answers",
  "exitCode",
];

function normalizeStatus(status: unknown): string {
  return typeof status === "string" && status.length > 0 ? status : "running";
}

export interface Timeline {
  apply(event: unknown): void;
  finalize(keepPendingRequests?: boolean): void;
  entries: TimelineEntry[];
  items: Map<string, TimelineItem>;
  readonly turn: string;
}

// 从已落库的规范事件重建时间线：user 气泡与条目按到达顺序排列；未 final 的条目视为中断
export function createTimeline(): Timeline {
  const entries: TimelineEntry[] = [];
  const items = new Map<string, TimelineItem>();
  let turn = "idle";

  function patchItem(itemId: unknown, patch: unknown): TimelineItem | undefined {
    const item = typeof itemId === "string" ? items.get(itemId) : undefined;
    if (item === undefined || patch === null || typeof patch !== "object") return undefined;
    const record = patch as Record<string, unknown>;
    for (const key of META_KEYS) {
      if (record[key] !== undefined) item[key] = record[key];
    }
    if (record.status !== undefined) item.status = normalizeStatus(record.status);
    return item;
  }

  function apply(raw: unknown): void {
    if (raw === null || typeof raw !== "object") return;
    const event = raw as Record<string, unknown>;
    if (typeof event.type !== "string") return;
    switch (event.type) {
      case "user-message": {
        entries.push({
          type: "user",
          text: typeof event.text === "string" ? event.text : "",
          ...(Array.isArray(event.attachments) && event.attachments.length > 0 ? { attachments: event.attachments } : {}),
        });
        return;
      }
      case "turn-start": {
        turn = "running";
        return;
      }
      case "turn-end": {
        turn = "idle";
        return;
      }
      case "item-start": {
        if (typeof event.itemId !== "string" || event.itemId.length === 0) return;
        const kind = typeof event.kind === "string" ? event.kind : "notice";
        const item: TimelineItem = { itemId: event.itemId, kind, status: normalizeStatus(event.status) };
        for (const key of META_KEYS) {
          if (key !== "status" && event[key] !== undefined) item[key] = event[key];
        }
        if (kind === "assistant" || kind === "reasoning") {
          item.text = typeof item.text === "string" ? item.text : "";
        }
        if (kind === "notice" || kind === "error") {
          item.text = typeof item.text === "string" ? item.text : "";
          item.finished = true;
        }
        items.set(item.itemId, item);
        entries.push({ type: "item", item });
        return;
      }
      case "item-update": {
        patchItem(event.itemId, event.patch);
        return;
      }
      case "item-final": {
        const patch = event.patch !== null && typeof event.patch === "object" ? (event.patch as Record<string, unknown>) : {};
        const item = patchItem(event.itemId, { ...patch, status: patch.status ?? "done" });
        if (item !== undefined) item.finished = true;
        return;
      }
      case "item-delta": {
        if (typeof event.itemId !== "string") return;
        const item = items.get(event.itemId);
        if (item === undefined) return;
        const field = event.field === "input" ? "input" : "text";
        const current = typeof item[field] === "string" ? (item[field] as string) : "";
        item[field] = `${current}${typeof event.delta === "string" ? event.delta : ""}`;
        return;
      }
      default:
        return;
    }
  }

  // keepPendingRequests：回合仍在跑（驱动还等着 control_response），pending 的审批/提问不能收敛成 cancelled
  function finalize(keepPendingRequests = false): void {
    for (const item of items.values()) {
      if (item.finished) continue;
      if (keepPendingRequests && item.status === "pending" && (item.kind === "approval" || item.kind === "question")) continue;
      item.finished = true;
      if (item.kind === "approval" || item.kind === "question") {
        if (item.status === "pending") item.status = "cancelled";
      } else {
        item.status = "interrupted";
      }
    }
    if (turn === "running" && !keepPendingRequests) turn = "idle";
  }

  return {
    apply,
    finalize,
    entries,
    items,
    get turn() {
      return turn;
    },
  };
}

export function projectEvents(events: readonly unknown[], keepPendingRequests = false): TimelineProjection {
  const timeline = createTimeline();
  for (const event of events) {
    timeline.apply(event);
  }
  timeline.finalize(keepPendingRequests);
  return { entries: timeline.entries, turn: timeline.turn };
}
