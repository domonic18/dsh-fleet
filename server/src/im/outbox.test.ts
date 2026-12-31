import { afterEach, beforeEach, describe, expect, it, vi } from "vitest";
import { memoryTable } from "../agents/memory-table-fixture.js";
import { createOutbox } from "./outbox.js";
import type { OutboxRecord } from "./state.js";

function setup(send: (channel: string, chatId: string, text: string) => Promise<void>): {
  table: ReturnType<typeof memoryTable<OutboxRecord>>;
  warn: ReturnType<typeof vi.fn>;
  outbox: ReturnType<typeof createOutbox>;
} {
  let counter = 0;
  const table = memoryTable<OutboxRecord>();
  const warn = vi.fn();
  const outbox = createOutbox({ table, send, now: () => Date.now(), warn, newId: () => `id-${String(++counter)}` });
  return { table, warn, outbox };
}

describe("发件箱", () => {
  beforeEach(() => {
    vi.useFakeTimers();
  });
  afterEach(() => {
    vi.useRealTimers();
  });

  it("发送成功后记录删除", async () => {
    const sent: string[] = [];
    const { table, outbox } = setup(async (_channel, _chatId, text) => {
      sent.push(text);
    });
    outbox.start();
    await outbox.enqueue("feishu", "oc_chat", "修好了");
    await vi.advanceTimersByTimeAsync(0);
    expect(sent).toEqual(["修好了"]);
    expect(table.map.size).toBe(0);
  });

  it("发送失败按 1s → 2s → 4s 退避重试，成功后删除", async () => {
    let calls = 0;
    const { table, outbox } = setup(async () => {
      calls += 1;
      if (calls < 3) throw new Error("network");
    });
    outbox.start();
    await outbox.enqueue("feishu", "oc_chat", "修好了");
    await vi.advanceTimersByTimeAsync(0);
    expect(calls).toBe(1);
    expect(outbox.pending()[0]?.attempts).toBe(1);

    await vi.advanceTimersByTimeAsync(999);
    expect(calls).toBe(1);
    await vi.advanceTimersByTimeAsync(1);
    expect(calls).toBe(2);
    await vi.advanceTimersByTimeAsync(1999);
    expect(calls).toBe(2);
    await vi.advanceTimersByTimeAsync(1);
    expect(calls).toBe(3);
    expect(table.map.size).toBe(0);
  });

  it("连续失败 8 次后丢弃并告警", async () => {
    const { table, warn, outbox } = setup(async () => {
      throw new Error("network");
    });
    outbox.start();
    await outbox.enqueue("feishu", "oc_chat", "修好了");
    await vi.advanceTimersByTimeAsync(0);
    // 1 + 2 + 4 + 8 + 16 + 30 + 30 秒，共 8 次尝试
    await vi.advanceTimersByTimeAsync(91_000);
    expect(table.map.size).toBe(0);
    expect(warn).toHaveBeenCalledTimes(1);
    expect(String(warn.mock.calls[0]?.[0])).toContain("重试 8 次后丢弃");
  });

  it("未启动时不发；重启后接着发上次没发出去的", async () => {
    const first = setup(async () => {
      throw new Error("network");
    });
    await first.outbox.enqueue("feishu", "oc_chat", "修好了");
    await vi.advanceTimersByTimeAsync(0);
    expect(first.outbox.pending()).toHaveLength(1);
    first.outbox.dispose();

    const sent: string[] = [];
    const second = createOutbox({
      table: first.table,
      now: () => Date.now(),
      send: async (_channel, _chatId, text) => {
        sent.push(text);
      },
    });
    second.start();
    await vi.advanceTimersByTimeAsync(0);
    expect(sent).toEqual([]);
    await vi.advanceTimersByTimeAsync(1000);
    expect(sent).toEqual(["修好了"]);
    expect(first.table.map.size).toBe(0);
  });

  it("损坏的记录跳过并告警，不影响正常发送", async () => {
    const sent: string[] = [];
    const { table, warn, outbox } = setup(async (_channel, _chatId, text) => {
      sent.push(text);
    });
    await table.put("bad", { id: "bad", channel: "feishu" } as unknown as OutboxRecord);
    outbox.start();
    await outbox.enqueue("feishu", "oc_chat", "修好了");
    await vi.advanceTimersByTimeAsync(0);
    expect(sent).toEqual(["修好了"]);
    expect(outbox.pending()).toEqual([]);
    expect(warn).toHaveBeenCalledTimes(1);
    expect(String(warn.mock.calls[0]?.[0])).toContain("IM 记录 bad 损坏，已跳过");
  });
});
