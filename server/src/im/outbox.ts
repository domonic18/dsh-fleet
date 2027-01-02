import { randomUUID } from "node:crypto";
import type { Table } from "../agents/types.js";
import { createRecordReader } from "../shared/record-table.js";
import { outboxProblems } from "./state.js";
import type { OutboxRecord } from "./state.js";

const MAX_ATTEMPTS = 8;
const BACKOFF_MS = [1000, 2000, 4000, 8000, 16000, 30000, 30000];

export interface OutboxOptions {
  table: Table<OutboxRecord>;
  send(channel: string, chatId: string, text: string): Promise<void>;
  now(): number;
  newId?(): string;
  warn?(message: string): void;
}

export interface Outbox {
  start(): void;
  enqueue(channel: string, chatId: string, text: string): Promise<void>;
  pending(): OutboxRecord[];
  dispose(): void;
}

// 最终答复的持久发件箱：发不出去就退避重试（1s → 30s），服务重启后接着发；
// 连续失败 MAX_ATTEMPTS 次后丢弃并告警——宁可少一条答复，也不让坏记录永远重试
export function createOutbox(options: OutboxOptions): Outbox {
  const { table, send, now } = options;
  const newId = options.newId ?? ((): string => randomUUID());
  let stopped = true;
  let timer: NodeJS.Timeout | undefined;
  let current: Promise<void> = Promise.resolve();

  const records = createRecordReader(table, outboxProblems, options.warn, "IM");

  function schedule(at: number): void {
    if (stopped) return;
    if (timer !== undefined) clearTimeout(timer);
    timer = setTimeout(() => {
      timer = undefined;
      void flush();
    }, Math.max(0, at - now()));
    timer.unref();
  }

  async function drain(): Promise<void> {
    let earliest = Number.POSITIVE_INFINITY;
    for (const record of records()) {
      if (record.nextAt > now()) {
        earliest = Math.min(earliest, record.nextAt);
        continue;
      }
      try {
        await send(record.channel, record.chatId, record.text);
        await table.delete(record.id);
      } catch (error) {
        const attempts = record.attempts + 1;
        if (attempts >= MAX_ATTEMPTS) {
          await table.delete(record.id);
          options.warn?.(`发件箱消息 ${record.id} 重试 ${attempts} 次后丢弃：${error instanceof Error ? error.message : String(error)}`);
          continue;
        }
        const nextAt = now() + (BACKOFF_MS[attempts - 1] ?? 30000);
        await table.put(record.id, { ...record, attempts, nextAt });
        earliest = Math.min(earliest, nextAt);
      }
    }
    if (earliest !== Number.POSITIVE_INFINITY) schedule(earliest);
  }

  // 发送严格串行：入队发生在 drain 途中时，新记录由排在其后的下一次 drain 处理，不会漏
  function flush(): Promise<void> {
    current = current.then(drain, drain);
    return current;
  }

  return {
    start() {
      stopped = false;
      void flush();
    },
    async enqueue(channel, chatId, text) {
      const id = newId();
      await table.put(id, { id, channel, chatId, text, attempts: 0, nextAt: now(), createdAt: new Date(now()).toISOString() });
      void flush();
    },
    pending: records,
    dispose() {
      stopped = true;
      if (timer !== undefined) clearTimeout(timer);
      timer = undefined;
    },
  };
}
