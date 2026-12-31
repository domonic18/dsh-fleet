import type { ConversationRecord, ItemStatus, TranscriptRecord, UserMessageOrigin, UserMessageOriginDetail } from "./types.js";

export interface TimelineItem {
  itemId: string;
  kind: string;
  status: ItemStatus;
  finished?: boolean;
  [key: string]: unknown;
}

export type TimelineEntry =
  | { type: "user"; text: string; attachments?: unknown; origin?: UserMessageOrigin; originDetail?: UserMessageOriginDetail }
  | { type: "item"; item: TimelineItem };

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
  "resolvedBy",
  "exitCode",
];

function isRecord(value: unknown): value is Record<string, unknown> {
  return value !== null && typeof value === "object" && !Array.isArray(value);
}

// 落库的事件来自各协议驱动，结构只做形状校验：未知状态串原样保留（客户端按字符串渲染）
function normalizeStatus(status: unknown): ItemStatus {
  return typeof status === "string" && status.length > 0 ? (status as ItemStatus) : "running";
}

export interface Timeline {
  apply(event: unknown): void;
  finalize(turnLive?: boolean): void;
  entries: TimelineEntry[];
  items: Map<string, TimelineItem>;
  readonly turn: string;
}

// 从已落库的规范事件重建时间线：user 气泡与条目按到达顺序排列；未 final 的条目视为中断，
// 除非回合仍在跑（turnLive）：那时它们只是还没收尾，保持原状等实时流的 item-final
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
        const detail = isRecord(event.originDetail) ? event.originDetail : undefined;
        entries.push({
          type: "user",
          text: typeof event.text === "string" ? event.text : "",
          ...(Array.isArray(event.attachments) && event.attachments.length > 0 ? { attachments: event.attachments } : {}),
          ...(typeof event.origin === "string" ? { origin: event.origin as UserMessageOrigin } : {}),
          ...(detail !== undefined && typeof detail.channel === "string" && typeof detail.senderId === "string" && typeof detail.chatId === "string" && typeof detail.messageId === "string"
            ? { originDetail: detail as unknown as UserMessageOriginDetail }
            : {}),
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

  function finalize(turnLive = false): void {
    for (const item of items.values()) {
      if (item.finished || turnLive) continue;
      item.finished = true;
      if (item.kind === "approval" || item.kind === "question") {
        if (item.status === "pending") item.status = "cancelled";
      } else {
        item.status = "interrupted";
      }
    }
    if (turn === "running" && !turnLive) turn = "idle";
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

export function projectEvents(events: readonly unknown[], turnLive = false): TimelineProjection {
  const timeline = createTimeline();
  for (const event of events) {
    timeline.apply(event);
  }
  timeline.finalize(turnLive);
  return { entries: timeline.entries, turn: timeline.turn };
}
