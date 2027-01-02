import { createHash, randomInt } from "node:crypto";
import type { Table } from "../agents/types.js";
import { createRecordReader } from "../shared/record-table.js";
import { bindingProblems } from "./state.js";
import type { BindingRecord, PairTicket } from "./types.js";
import { createSerialQueue } from "../shared/serial.js";

export const PAIR_TTL_MS = 60 * 60 * 1000;
const MAX_FAILED_PER_HOUR = 5;
const CODE_SPACE = 1_000_000;

export type PairResult = { ok: true; binding: BindingRecord } | { ok: false; error: string };

export interface Bindings {
  beginPair(channel: string, conversationId: string): PairTicket;
  pair(channel: string, chatId: string, senderId: string, code: string): Promise<PairResult>;
  findByChat(channel: string, chatId: string): BindingRecord | undefined;
  findByConversation(channel: string, conversationId: string): BindingRecord | undefined;
  list(): BindingRecord[];
  removeByConversation(channel: string, conversationId: string): Promise<boolean>;
  removeByChat(channel: string, chatId: string): Promise<boolean>;
}

interface Ticket extends PairTicket {
  conversationId: string;
}

// 通道名与平台会话 id 都来自外部：哈希成定长文件名，路径穿越与超长文件名都无从谈起
export function chatKey(channel: string, chatId: string): string {
  return createHash("sha256").update(`${channel}\u0000${chatId}`, "utf8").digest("hex");
}

export function createBindings(deps: { table: Table<BindingRecord>; now(): number; warn?: (message: string) => void }): Bindings {
  const { table, now } = deps;
  const tickets = new Map<string, Ticket>();
  const failures = new Map<string, { count: number; resetAt: number }>();

  // 写操作串行：唯一性判定是读-改-写，并发配对不能交错
  const serial = createSerialQueue();

  function read(key: string): BindingRecord | undefined {
    const record = table.get(key);
    if (record === undefined) return undefined;
    return bindingProblems(record).length === 0 ? record : undefined;
  }

  const list = createRecordReader(table, bindingProblems, deps.warn, "IM");

  function prune(now: number): void {
    for (const [key, ticket] of tickets) if (ticket.expiresAt <= now) tickets.delete(key);
    for (const [key, failure] of failures) if (failure.resetAt <= now) failures.delete(key);
  }

  function beginPair(channel: string, conversationId: string): PairTicket {
    const at = now();
    prune(at);
    for (const [key, ticket] of tickets) {
      if (ticket.conversationId === conversationId) tickets.delete(key);
    }
    let code = String(randomInt(0, CODE_SPACE)).padStart(6, "0");
    for (let attempt = 0; attempt < 10 && tickets.has(`${channel}:${code}`); attempt += 1) {
      code = String(randomInt(0, CODE_SPACE)).padStart(6, "0");
    }
    const ticket: Ticket = { code, expiresAt: at + PAIR_TTL_MS, conversationId };
    tickets.set(`${channel}:${code}`, ticket);
    return { code, expiresAt: ticket.expiresAt };
  }

  function pair(channel: string, chatId: string, senderId: string, code: string): Promise<PairResult> {
    return serial(async () => {
      const at = now();
      prune(at);
      const attemptKey = `${channel}\u0000${senderId}`;
      const failed = failures.get(attemptKey);
      if (failed !== undefined && failed.count >= MAX_FAILED_PER_HOUR) {
        const minutes = Math.max(1, Math.ceil((failed.resetAt - at) / 60_000));
        return { ok: false, error: `配对码错误次数过多，请 ${minutes} 分钟后再试` };
      }
      const ticketKey = `${channel}:${code}`;
      const ticket = tickets.get(ticketKey);
      if (ticket === undefined) {
        failures.set(attemptKey, { count: (failed?.count ?? 0) + 1, resetAt: failed?.resetAt ?? at + PAIR_TTL_MS });
        return { ok: false, error: "配对码无效或已过期，请在 fleet 里重新生成" };
      }
      tickets.delete(ticketKey);
      failures.delete(attemptKey);
      // 一个私聊 ↔ 一个对话：双向唯一，新绑定两边都让位
      const binding: BindingRecord = { channel, chatId, conversationId: ticket.conversationId, boundAt: new Date(at).toISOString() };
      await table.put(chatKey(channel, chatId), binding);
      for (const old of list()) {
        if (old.channel === channel && old.conversationId === binding.conversationId && old.chatId !== chatId) {
          await table.delete(chatKey(old.channel, old.chatId));
        }
      }
      return { ok: true, binding };
    });
  }

  return {
    beginPair,
    pair,
    findByChat: (channel, chatId) => read(chatKey(channel, chatId)),
    findByConversation: (channel, conversationId) => list().find((record) => record.channel === channel && record.conversationId === conversationId),
    list,
    removeByConversation: (channel, conversationId) =>
      serial(async () => {
        const found = list().find((record) => record.channel === channel && record.conversationId === conversationId);
        if (found === undefined) return false;
        await table.delete(chatKey(found.channel, found.chatId));
        return true;
      }),
    // 按 key 直删：损坏的记录也一并清掉
    removeByChat: (channel, chatId) =>
      serial(async () => {
        const key = chatKey(channel, chatId);
        if (table.get(key) === undefined) return false;
        await table.delete(key);
        return true;
      }),
  };
}
