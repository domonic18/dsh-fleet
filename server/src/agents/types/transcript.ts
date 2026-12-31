import type { AttachmentMeta } from "../attachments.js";

export interface ApprovalOption {
  id: string;
  label: string;
  kind: string;
}

export interface QuestionOption {
  label: string;
  description?: string;
}

export interface Question {
  id: string;
  question: string;
  header?: string;
  options?: QuestionOption[];
}

export interface Decision {
  optionId: string;
  label?: string;
}

// 应答出处：谁在哪个通道处理了这条审批 / 提问（fleet 界面据此显示「由 X 在飞书里应答」）
export interface ResolvedBy {
  channel: string;
  senderId: string;
  senderName?: string;
}

export type QuestionAnswers = Record<string, { answers: string[] }>;

// 条目生命周期状态：running / pending 进行中，done / resolved / answered 正常收尾，failed / cancelled / interrupted 异常收尾
export type ItemStatus = "running" | "pending" | "done" | "failed" | "cancelled" | "interrupted" | "resolved" | "answered";

export interface DiffInfo {
  path: string;
  oldText: string;
  newText: string;
}

export interface ItemPatch {
  text?: string;
  title?: string;
  detail?: string;
  toolName?: string;
  input?: string;
  diff?: DiffInfo;
  requestId?: string;
  options?: ApprovalOption[];
  questions?: Question[];
  status?: ItemStatus;
  output?: string;
  decision?: Decision;
  answers?: QuestionAnswers;
  resolvedBy?: ResolvedBy;
  exitCode?: number;
}

// 消息来源通道：M6 飞书等新入口接入时往这里加值（旧记录不带 origin）
export type UserMessageOrigin = "web" | "im";

// IM 来源的出处：通道、发送者、会话与平台消息 id。只落转录供追溯，不进 prompt 正文
export interface UserMessageOriginDetail {
  channel: string;
  senderId: string;
  senderName?: string;
  chatId: string;
  messageId: string;
}

export interface UserMessageEvent {
  type: "user-message";
  text: string;
  attachments?: AttachmentMeta[];
  origin?: UserMessageOrigin;
  originDetail?: UserMessageOriginDetail;
}

export interface TurnStartEvent {
  type: "turn-start";
}

export type TurnStatus = "ok" | "error" | "cancelled";

export interface TurnUsage {
  durationMs?: number; inputTokens?: number; outputTokens?: number; cacheReadTokens?: number; cacheCreationTokens?: number; costUsd?: number;
}

export interface TurnEndEvent {
  type: "turn-end"; status: TurnStatus; error?: string; usage?: TurnUsage;
}

export interface ItemStartEvent extends ItemPatch {
  type: "item-start";
  itemId: string;
  kind: string;
}

export interface ItemUpdateEvent {
  type: "item-update";
  itemId: string;
  patch: ItemPatch;
}

export interface ItemFinalEvent {
  type: "item-final";
  itemId: string;
  patch: ItemPatch;
}

export type TranscriptEvent =
  | UserMessageEvent
  | TurnStartEvent
  | TurnEndEvent
  | ItemStartEvent
  | ItemUpdateEvent
  | ItemFinalEvent;

export interface ItemDeltaEvent {
  type: "item-delta";
  itemId: string;
  field: "text" | "input";
  delta: string;
}

export type TimelineEvent = TranscriptEvent | ItemDeltaEvent;

export interface TranscriptRecord {
  conversationId: string;
  seq: number;
  at: string;
  event: TranscriptEvent;
}

// 转录落库后的全局出口（M7 审计用量 / M6 通道同步用）
export type TranscriptListener = (conversationId: string, record: TranscriptRecord) => void;
