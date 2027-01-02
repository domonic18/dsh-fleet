import { join } from "node:path";
import { isSafeId } from "../agents/ids.js";
import { createFsTable } from "../agents/store-fs.js";
import type { Table } from "../agents/types.js";
import type { BindingRecord } from "./types.js";
import { isRecord } from "../shared/json.js";

export interface OutboxRecord {
  id: string;
  channel: string;
  chatId: string;
  text: string;
  attempts: number;
  nextAt: number;
  createdAt: string;
}

export interface ImState {
  bindings: Table<BindingRecord>;
  outbox: Table<OutboxRecord>;
}

const MAX_FIELD = 200;
const MAX_OUTBOX_TEXT = 512 * 1024;

function isField(value: unknown): value is string {
  return typeof value === "string" && value.length > 0 && value.length <= MAX_FIELD;
}

// 落盘记录也要过校验：手工改坏的记录不进业务流程
export function bindingProblems(raw: unknown): string[] {
  if (!isRecord(raw)) return ["记录不是对象"];
  const problems: string[] = [];
  if (!isField(raw.channel)) problems.push("channel 无效");
  if (!isField(raw.chatId)) problems.push("chatId 无效");
  if (!isSafeId(raw.conversationId)) problems.push("conversationId 无效");
  if (!isField(raw.boundAt)) problems.push("boundAt 无效");
  return problems;
}

export function outboxProblems(raw: unknown): string[] {
  if (!isRecord(raw)) return ["记录不是对象"];
  const problems: string[] = [];
  if (!isSafeId(raw.id)) problems.push("id 无效");
  if (!isField(raw.channel)) problems.push("channel 无效");
  if (!isField(raw.chatId)) problems.push("chatId 无效");
  if (typeof raw.text !== "string" || raw.text.length === 0 || raw.text.length > MAX_OUTBOX_TEXT) problems.push("text 无效");
  if (typeof raw.attempts !== "number" || !Number.isInteger(raw.attempts) || raw.attempts < 0) problems.push("attempts 无效");
  if (typeof raw.nextAt !== "number" || !Number.isFinite(raw.nextAt)) problems.push("nextAt 无效");
  if (!isField(raw.createdAt)) problems.push("createdAt 无效");
  return problems;
}

export function createImState(options: { dir: string; warn?: (message: string) => void }): ImState {
  const table = <T>(name: string): Table<T> =>
    createFsTable<T>({ dir: join(options.dir, name), ...(options.warn === undefined ? {} : { warn: options.warn }) });
  return { bindings: table("bindings"), outbox: table("outbox") };
}
