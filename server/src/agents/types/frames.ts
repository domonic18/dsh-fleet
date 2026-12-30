import type { ConversationRecord } from "./conversation.js";
import type { TranscriptEvent } from "./transcript.js";

export type DeltaField = "text" | "input" | "output";

export interface MetaPatch {
  sessionRef?: string;
  model?: string;
}

export interface EventPayload {
  kind: "event";
  seq: number;
  at: string;
  event: TranscriptEvent;
}

export interface DeltaPayload {
  kind: "delta";
  itemId: string;
  field: DeltaField;
  delta: string;
}

export interface StatusPayload {
  kind: "status";
  conversation: ConversationRecord;
}

// 客户端要据以改变行为的提示才带 code（文案只给人看，不参与判定）
export type NoticeCode = "deleted";

export interface NoticePayload {
  kind: "notice";
  text: string;
  code?: NoticeCode;
}

export type BroadcastPayload = EventPayload | DeltaPayload | StatusPayload | NoticePayload;

export type BroadcastListener = (payload: BroadcastPayload) => void;
