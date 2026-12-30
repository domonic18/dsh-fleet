import { describe, expect, it } from "vitest";
import { createEventLog } from "./event-log.js";
import { createAgentsStore } from "./store.js";
import type { ConversationRecord, Table, TranscriptRecord, WorkspaceRecord } from "./types.js";

function memoryTable<T>(): Table<T> {
  const map = new Map<string, T>();
  return {
    get: (key) => map.get(key),
    keys: () => [...map.keys()],
    put: async (key, value) => {
      map.set(key, value);
    },
    delete: async (key) => {
      map.delete(key);
    },
    deleteMany: async (keys) => {
      for (const key of keys) map.delete(key);
    },
  };
}

function makeLog() {
  return createEventLog({
    store: createAgentsStore({
      workspaces: memoryTable<WorkspaceRecord>(),
      conversations: memoryTable<ConversationRecord>(),
      transcript: memoryTable<TranscriptRecord>(),
    }),
    iso: () => "2026-12-31T00:00:00.000Z",
  });
}

const nextTick = (): Promise<void> => new Promise((resolve) => setTimeout(resolve, 0));

describe("event-log 事件链", () => {
  it("任务抛错：等结果的调用方拿到 reject；链不断，后续任务照常执行", async () => {
    const log = makeLog();
    const failing = log.enqueue("c1", async (): Promise<number> => {
      throw new Error("boom");
    });
    const order: string[] = [];
    const following = log.enqueue("c1", async (): Promise<number> => {
      order.push("after");
      return 7;
    });
    const chain = log.awaitChain("c1");
    await expect(failing).rejects.toThrow("boom");
    expect(await following).toBe(7);
    expect(order).toEqual(["after"]);
    await chain;
    await nextTick();
    expect(log.awaitChain("c1")).toBeUndefined();
  });

  it("不接返回值的调用（驱动回调里的 emit）失败不产生未处理拒绝", async () => {
    const unhandled: unknown[] = [];
    const onUnhandled = (reason: unknown): void => {
      unhandled.push(reason);
    };
    process.on("unhandledRejection", onUnhandled);
    try {
      const log = makeLog();
      void log.enqueue("c2", async (): Promise<void> => {
        throw new Error("无人接的错误");
      });
      expect(await log.enqueue("c2", async () => "done")).toBe("done");
      await nextTick();
    } finally {
      process.off("unhandledRejection", onUnhandled);
    }
    expect(unhandled).toEqual([]);
  });
});
