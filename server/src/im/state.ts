import { join } from "node:path";
import { isSafeId } from "../agents/ids.js";
import { createFsTable } from "../agents/store-fs.js";
import type { Table } from "../agents/types.js";
import type { BindingRecord } from "./types.js";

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

function isRecord(value: unknown): value is Record<string, unknown> {
  return value !== null && typeof value === "object" && !Array.isArray(value);
}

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

// 读全表并校验：损坏的记录跳过，每个坏键只告警一次（读全表是热路径，不能每读一次刷一条日志）
export function createRecordReader<T>(table: Table<T>, problems: (raw: unknown) => string[], warn?: (message: string) => void): () => T[] {
  const warned = new Set<string>();
  return () => {
    const valid: T[] = [];
    for (const key of table.keys()) {
      const record = table.get(key);
      if (record === undefined) continue;
      const found = problems(record);
      if (found.length === 0) {
        valid.push(record);
      } else if (!warned.has(key)) {
        warned.add(key);
        warn?.(`IM 记录 ${key} 损坏，已跳过：${found.join("；")}`);
      }
    }
    return valid;
  };
}

export function createImState(options: { dir: string; warn?: (message: string) => void }): ImState {
  const table = <T>(name: string): Table<T> =>
    createFsTable<T>({ dir: join(options.dir, name), ...(options.warn === undefined ? {} : { warn: options.warn }) });
  return { bindings: table("bindings"), outbox: table("outbox") };
}
